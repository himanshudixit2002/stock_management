"""What is true in a shop right now, read once and shared by everything that answers.

Products, what moved in the last months, sales and purchase bills, customers,
suppliers, batches and goods on order, straight from the database. From those
come the figures nobody types in: how fast something sells, when to buy it
again, what each sale brought in.

Sales follow the rules of the app's Reports page (``lib/services/shop_report.dart``
and ``profit_loss_summary.dart``): drafts and cancelled bills are not sales, what
came back is taken off, tax is not income, and goods that left without a bill are
kept apart from those on one. ``test_sums.py`` holds examples both must agree on.

A snapshot is kept for a short while and dropped at once when something is
changed here.
"""

from __future__ import annotations

import math
import os
import re
import threading
import time
from collections import Counter, OrderedDict, defaultdict
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field, replace
from datetime import date, datetime, timedelta, timezone
from typing import Any, Dict, FrozenSet, Iterable, List, Optional, Tuple
from zoneinfo import ZoneInfo

import db
import demand
import expenses
import local_shop
import money
import place_names
import plan_limits
import units
import who

DEFAULT_TZ = ZoneInfo(os.environ.get("APP_TIMEZONE", "Asia/Kolkata"))

# "Sold lately" on a product, unless other days are asked for.
WINDOW_DAYS = 90
# How far back stock moves and bills are read. Older bills are only read when
# somebody still has to pay them.
MOVES_DAYS = demand.LOOK_BACK_DAYS
BILL_DAYS = int(os.environ.get("FACTS_BILL_DAYS", "400"))
TTL_SECONDS = float(os.environ.get("FACTS_TTL_SECONDS", "45"))
MAX_PRODUCTS = int(os.environ.get("FACTS_MAX_PRODUCTS", "20000"))
MAX_MOVES = int(os.environ.get("FACTS_MAX_TRANSACTIONS", "20000"))
MAX_BILLS = int(os.environ.get("FACTS_MAX_INVOICES", "10000"))
# The phone holds this many changes of stock (``transactionFetchLimit`` in
# stock_provider.dart). What to buy goes by the same ones here, or a busy shop would
# hear one number from Nova and read another on the page. A month of history is nearly
# as good as four: 1.7 of 100 sales lost instead of 1.5.
PLAN_MOVES = 2000
# Moves and bills from before the last days are read once and used again for a while.
RECENT_DAYS = 3
PAST_SECONDS = float(os.environ.get("FACTS_PAST_SECONDS", "1800"))
TROUBLE_SECONDS = 5.0
MOST_PASTS = 6

EXPIRY_SOON_DAYS = 30
NOT_SELLING_DAYS = 60
# Too new to be called unsold.
NEW_DAYS = 30
TOO_MUCH_DAYS = 90.0
TOO_MUCH_UNITS = 15
# Below this share of products with any sale, "it does not sell" cannot be told
# apart from "nobody writes the sales down".
MIN_HISTORY_COVERAGE = 0.05

UNPAID = ("sent", "partiallyPaid", "overdue")
NOT_A_SALE = {"draft", "cancelled"}


def _now() -> datetime:
    return datetime.now(timezone.utc)


def local_day(when: datetime, tz: ZoneInfo = DEFAULT_TZ) -> date:
    aware = when if when.tzinfo is not None else when.replace(tzinfo=timezone.utc)
    return aware.astimezone(tz).date()


def today() -> date:
    return local_day(_now())


# ---------------------------------------------------------------------------
# Reading fields that may hold anything
# ---------------------------------------------------------------------------


def _to_dt(value: Any) -> Optional[datetime]:
    """A stored time, whatever shape it was saved in, or None."""
    if value is None or isinstance(value, bool):
        return None
    if isinstance(value, datetime):
        return value if value.tzinfo else value.replace(tzinfo=timezone.utc)
    if isinstance(value, (int, float)):
        seconds = value / 1000.0 if value > 1e11 else float(value)
        try:
            return datetime.fromtimestamp(seconds, tz=timezone.utc)
        except (OverflowError, OSError, ValueError):
            return None
    if isinstance(value, str) and value.strip():
        raw = value.strip().replace("Z", "+00:00")
        for text in (raw, raw[:10]):
            try:
                found = datetime.fromisoformat(text)
                return found if found.tzinfo else found.replace(tzinfo=timezone.utc)
            except ValueError:
                continue
    return None


def _num(value: Any, default: float = 0.0) -> float:
    if isinstance(value, bool) or value is None:
        return default
    try:
        n = float(value.strip() if isinstance(value, str) else value)
    except (TypeError, ValueError, OverflowError):
        return default
    return n if math.isfinite(n) else default


def _int(value: Any, default: int = 0) -> int:
    return int(_num(value, float(default)))


def _flag(value: Any, default: bool) -> bool:
    """A stored yes/no, read the way the app's ``safeBool`` reads it."""
    if isinstance(value, str):
        return value.lower() == "true"
    if isinstance(value, int):
        return value != 0
    return default


def _text(value: Any, default: str = "") -> str:
    return default if value is None else (str(value).strip() or default)


def _cost(value: Any) -> Optional[float]:
    """What one piece cost. Missing stays None: unknown is not nothing."""
    if value is None or isinstance(value, bool):
        return None
    n = _num(value, math.nan)
    return None if math.isnan(n) else max(0.0, n)


# ---------------------------------------------------------------------------
# What a shop has
# ---------------------------------------------------------------------------


@dataclass
class ProductFact:
    id: str
    barcode: str
    name: str
    category: str = "General"
    # The big category, when it stands on a small shelf of it: "Cream" is on "Biscuits".
    big_category: str = ""
    brand: str = ""
    size: str = ""
    # Every quantity is counted in this.
    unit: str = "pcs"
    # "1 box = 10 pcs" is ("box", 10). One means there is no pack.
    pack_unit: str = ""
    units_per_pack: int = 1

    quantity: int = 0
    held_quantity: int = 0
    available_qty: int = 0
    on_the_way: int = 0
    # In an order that is written and not sent to the supplier yet.
    drafted: int = 0
    min_threshold: int = 10

    cost_price: float = 0.0
    selling_price: float = 0.0
    mrp: float = 0.0
    # GST in percent, when the shop has written it down for this product.
    tax_rate: Optional[float] = None

    location: str = ""
    location_quantities: Dict[str, int] = field(default_factory=dict)

    vendor_id: str = ""
    vendor_name: str = ""
    lead_time_days: int = 0

    # Days since it was added, when that is known.
    age_days: Optional[int] = None
    units_out_window: int = 0
    daily_burn_rate: float = 0.0
    # 999 when it does not sell, so it cannot run out.
    days_of_supply: float = 999.0
    days_since_last_sale: Optional[int] = None
    health: str = "optimal"      # at_risk | dead_stock | no_history | overstocked | optimal

    reorder_point: int = 0
    suggested_reorder_qty: int = 0
    needs_reorder: bool = False

    @property
    def counts_in(self) -> str:
        """The category to add it up by."""
        return self.big_category or self.category

    def is_in(self, categories: Iterable[str]) -> bool:
        """Whether it is in one of these. Whoever says "biscuits" means its small shelves too."""
        return self.category in categories or (bool(self.big_category) and self.big_category in categories)

    @property
    def stock_value(self) -> float:
        return self.quantity * self.selling_price

    @property
    def cost_value(self) -> float:
        return self.quantity * self.cost_price

    @property
    def is_out_of_stock(self) -> bool:
        return self.quantity <= 0

    @property
    def is_low_stock(self) -> bool:
        return 0 < self.quantity <= self.min_threshold

    @property
    def has_pack(self) -> bool:
        return self.units_per_pack > 1 and bool(self.pack_unit)

    @property
    def unit_margin(self) -> float:
        return self.selling_price - self.cost_price

    @property
    def margin_pct(self) -> Optional[float]:
        """None when a price is missing: unknown is not zero."""
        if self.cost_price <= 0 or self.selling_price <= 0:
            return None
        return round(self.unit_margin / self.selling_price * 100, 1)

    @property
    def sells(self) -> bool:
        return self.daily_burn_rate > 0

    def in_packs(self, quantity: int) -> str:
        """'5 box 3 pcs': how the app shows `quantity` of this product."""
        return units.breakdown(quantity, self.unit, self.pack_unit, self.units_per_pack)


@dataclass
class BatchFact:
    id: str
    product_id: str
    product_name: str
    batch_number: str
    expiry_date: Optional[datetime]
    quantity: int = 0
    status: str = "active"

    def days_until_expiry(self, now: Optional[datetime] = None) -> Optional[int]:
        if self.expiry_date is None:
            return None
        return (local_day(self.expiry_date) - local_day(now or _now())).days


@dataclass
class SaleLine:
    """One thing sold, or taken back: then the numbers are below zero."""

    at: datetime
    day: date
    product_id: str
    name: str
    units: int
    paid: float                          # with tax, what the customer paid
    profit: Optional[float] = None       # None when nobody wrote down the cost
    # The cost was written down as nothing, because the product had no buying price. As on
    # the Reports page it counts, and the real profit is lower.
    free: bool = False
    customer_id: str = ""
    customer: str = ""
    # The bill it was on. Empty for goods taken out of stock without one.
    bill: str = ""
    # The place it was taken from, when that was written down.
    place: str = ""


@dataclass
class Arrival:
    """Goods that came in."""

    day: date
    product_id: str
    name: str
    units: int


@dataclass
class ExpenseFact:
    """Money spent on running the shop."""

    day: date
    head: str
    amount: float
    paid: bool


@dataclass
class InvoiceFact:
    id: str
    number: str
    kind: str                            # sales | purchase | creditNote | ...
    status: str
    party_id: str
    party: str
    total: float = 0.0
    owing: float = 0.0
    credited_invoice: str = ""
    due: Optional[datetime] = None
    at: Optional[datetime] = None
    lines: List[SaleLine] = field(default_factory=list)
    # (day, amount, how)
    payments: List[Tuple[date, float, str]] = field(default_factory=list)

    @property
    def is_sale(self) -> bool:
        return self.kind == "sales"

    @property
    def counts(self) -> bool:
        return self.status not in NOT_A_SALE

    def days_late(self, now: Optional[datetime] = None) -> int:
        if self.owing <= 0 or self.due is None:
            return 0
        return max(0, (local_day(now or _now()) - local_day(self.due)).days)


@dataclass
class InventoryFacts:
    company_id: str
    version: int
    generated_at: float
    products: List[ProductFact] = field(default_factory=list)
    batches: List[BatchFact] = field(default_factory=list)
    invoices: List[InvoiceFact] = field(default_factory=list)
    # Goods taken out of stock with no bill behind them.
    loose_sales: List[SaleLine] = field(default_factory=list)
    arrivals: List[Arrival] = field(default_factory=list)
    # Read only when somebody asks for them, by [load_expenses].
    expenses: Optional[List[ExpenseFact]] = None
    customers: List[Dict[str, str]] = field(default_factory=list)
    vendors: List[Dict[str, str]] = field(default_factory=list)
    categories: List[Dict[str, str]] = field(default_factory=list)
    configured_locations: List[str] = field(default_factory=list)
    # What places were called once, or closed ones: {name: the place that is meant by it now}.
    places_before: Dict[str, str] = field(default_factory=dict)
    warnings: List[str] = field(default_factory=list)
    currency: str = ""
    # Whether the shop writes its buying prices with GST in them. None: not said.
    costs_include_tax: Optional[bool] = None
    bills_loaded: bool = False
    # False when the database did not give the products. That is not an empty shop.
    products_loaded: bool = True
    # Features that are switched off for this shop, or for all of them.
    closed: FrozenSet[str] = frozenset()

    _by_id: Dict[str, ProductFact] = field(default_factory=dict, repr=False)
    _by_barcode: Dict[str, ProductFact] = field(default_factory=dict, repr=False)

    def index(self) -> "InventoryFacts":
        self._by_id = {p.id: p for p in self.products if p.id}
        self._by_barcode = {p.barcode: p for p in self.products if p.barcode}
        if not self.history_is_reliable:
            for p in self.products:
                if p.health == "dead_stock":
                    p.health = "no_history"
        return self

    def for_asker(self) -> "InventoryFacts":
        """The same shop without the figures that whoever asks may not see (``who.py``).

        What is not there cannot slip out, whichever way it is asked for."""
        costs, profit = who.may(*who.COSTS), who.may(*who.PROFIT)
        if costs and profit:
            return self
        views = self.__dict__.setdefault("_views", {})
        if (costs, profit) not in views:
            def told(lines: List[SaleLine]) -> List[SaleLine]:
                return lines if profit else [replace(ln, profit=None, free=False) for ln in lines]

            views[(costs, profit)] = replace(
                self, products=self.products if costs else [replace(p, cost_price=0.0) for p in self.products],
                invoices=[replace(i, lines=told(i.lines)) for i in self.invoices], loose_sales=told(self.loose_sales),
            ).index()
        return views[(costs, profit)]

    def by_id(self, pid: str) -> Optional[ProductFact]:
        return self._by_id.get(str(pid).strip())

    def by_barcode(self, barcode: str) -> Optional[ProductFact]:
        return self._by_barcode.get(str(barcode).strip())

    def lookup(self, key: str) -> Optional[ProductFact]:
        k = str(key or "").strip()
        return (self._by_barcode.get(k) or self._by_id.get(k)) if k else None

    # ---------------- lists ----------------

    @property
    def history_coverage(self) -> float:
        """Share of the products with any sale lately."""
        if not self.products:
            return 0.0
        return sum(1 for p in self.products if p.units_out_window > 0) / len(self.products)

    @property
    def history_is_reliable(self) -> bool:
        return self.history_coverage >= MIN_HISTORY_COVERAGE

    @property
    def out_of_stock(self) -> List[ProductFact]:
        return [p for p in self.products if p.is_out_of_stock]

    @property
    def low_stock(self) -> List[ProductFact]:
        """Little left, but some."""
        return [p for p in self.products if p.is_low_stock]

    @property
    def needs_reorder(self) -> List[ProductFact]:
        """What to buy now, the one that is missed most first."""
        return sorted(
            (p for p in self.products if p.needs_reorder),
            key=lambda p: (not p.sells, p.days_of_supply, -p.daily_burn_rate * p.selling_price, p.name.lower()),
        )

    @property
    def overstocked(self) -> List[ProductFact]:
        return sorted((p for p in self.products if p.health == "overstocked"), key=lambda p: -p.cost_value)

    def not_selling(self, days: int = NOT_SELLING_DAYS) -> List[ProductFact]:
        """In stock and unsold for [days], the most money stuck first."""
        days = max(1, min(days, MOVES_DAYS))
        found = [
            p for p in self.products
            if p.quantity > 0
            and (p.days_since_last_sale is None or p.days_since_last_sale >= days)
            and (p.age_days is None or p.age_days >= min(days, NEW_DAYS))
        ]
        return sorted(found, key=lambda p: (-p.cost_value, p.name.lower()))

    @property
    def at_a_loss(self) -> List[ProductFact]:
        found = [p for p in self.products if p.margin_pct is not None and p.margin_pct <= 0]
        return sorted(found, key=lambda p: (p.margin_pct, p.name.lower()))

    def expiring(self, days: int = EXPIRY_SOON_DAYS, now: Optional[datetime] = None) -> List[BatchFact]:
        found = [
            (left, b) for b in self.batches
            if b.status == "active" and b.quantity > 0 and (left := b.days_until_expiry(now)) is not None and 0 <= left <= days
        ]
        return [b for _, b in sorted(found, key=lambda row: (row[0], row[1].product_name))]

    def expired(self, now: Optional[datetime] = None) -> List[BatchFact]:
        found = [
            b for b in self.batches
            if b.quantity > 0 and (
                b.status == "expired"
                or b.status == "active" and (left := b.days_until_expiry(now)) is not None and left < 0
            )
        ]
        return sorted(found, key=lambda b: (b.expiry_date or _now(), b.product_name))

    # ---------------- the shop's own words ----------------

    @property
    def known_locations(self) -> List[str]:
        """Places from the settings, and any that already hold stock."""
        seen = {name for name in self.configured_locations if name}
        for p in self.products:
            seen.update(k for k in p.location_quantities if k)
        return sorted(seen)

    @property
    def category_names(self) -> List[str]:
        seen = {p.category for p in self.products if p.category} | {c["name"] for c in self.categories}
        return sorted(seen, key=str.lower)

    @property
    def supplier_names(self) -> List[str]:
        seen = {p.vendor_name for p in self.products if p.vendor_name} | {v["name"] for v in self.vendors if v["name"]}
        return sorted(seen, key=str.lower)

    @property
    def customer_names(self) -> List[str]:
        seen = {c["name"] for c in self.customers if c["name"]}
        seen |= {i.party for i in self.invoices if i.is_sale and i.party_id and i.party}
        return sorted(seen, key=str.lower)

    def category_by_name(self, name: str) -> Optional[Dict[str, str]]:
        want = (name or "").strip().lower()
        return next((c for c in self.categories if c["name"].lower() == want), None) if want else None


# ---------------------------------------------------------------------------
# From documents to facts
# ---------------------------------------------------------------------------


@dataclass
class Move:
    """One change of stock, newest first in every list."""

    at: datetime
    product_id: str
    name: str
    kind: str
    units: int
    change: int
    reason: str = ""
    place: str = ""
    unit_cost: Optional[float] = None
    # For a change of unit, "1 box is 10 pcs now": the ten.
    factor: int = 1
    vendor_id: str = ""


_UNDO = "Undo"
_BILL_IN_REASON = re.compile(r"(?:Cancelled\s+)?INV\s*#\s*((?:[^\s\d:;,]+\s+)*\S+?)[:;,.]?(?=\s|$)", re.IGNORECASE)


def moves_from(rows: Iterable[Dict[str, Any]]) -> List[Move]:
    """The stock moves, without those made by mistake and taken back.

    The same as ``StockTransactionModel.withoutUndone``: undoing a wrong "add 11"
    used to read as eleven sold.
    """
    found: List[Move] = []
    for row in rows:
        at, pid = _to_dt(row.get("date")), _text(row.get("productId"))
        if at is None or not pid:
            continue
        kind, n = _text(row.get("type")), abs(_int(row.get("quantity")))
        change = {
            "stock_in": n, "stock_out": -n, "damage": -n,
        }.get(kind, _int(row.get("quantityDelta")) if kind in {"adjustment", "unit_conversion"} else 0)
        found.append(Move(
            at, pid, _text(row.get("productName")), kind, n, change, _text(row.get("reason")), _text(row.get("location")),
            _cost(row.get("unitCostAtSale")), max(1, _int(row.get("factor"), 1)), _text(row.get("vendorId")),
        ))
    found.sort(key=lambda m: m.at, reverse=True)
    gone: set = set()
    for i, undo in enumerate(found):
        opposite = {"stock_in": "stock_out", "stock_out": "stock_in"}.get(undo.kind)
        if not undo.reason.startswith(_UNDO) or opposite is None:
            continue
        gone.add(i)
        for j in range(i + 1, len(found)):
            other = found[j]
            if undo.at - other.at > timedelta(hours=1):
                break
            if (
                j not in gone and other.kind == opposite and not other.reason.startswith(_UNDO)
                and (other.product_id, other.units, other.place) == (undo.product_id, undo.units, undo.place)
            ):
                gone.add(j)
                break
    return [m for i, m in enumerate(found) if i not in gone]


def big_categories(categories: List[Dict[str, Any]]) -> Dict[str, str]:
    """The name of the big category, by the id of each small one. Two levels, as in the app."""
    known = {_text(c.get("id")): c for c in categories}
    found = {}
    for cid, c in known.items():
        big = known.get(_text(c.get("parentId")))
        above = known.get(_text(big.get("parentId"))) if big else None
        if above and _text(above.get("id")) not in {cid, _text(big.get("id"))}:
            big = above
        if big and _text(big.get("id")) != cid and _text(big.get("name")):
            found[cid] = _text(big.get("name"))
    return found


def product_from(
    raw: Dict[str, Any], moves: List[Move], vendors: Dict[str, Dict[str, Any]], coming: int, shop_days: int, now: datetime,
    usual_limit: int = demand.UNTOUCHED_LIMIT,
) -> ProductFact:
    """One product with how it sells. [shop_days]: how long moves have been written down.
    [usual_limit]: the low stock limit a new product gets in this shop."""
    shelves = {str(k): _int(v) for k, v in (raw.get("locationQuantities") or {}).items()}
    quantity, held = _int(raw.get("quantity")), max(0, _int(raw.get("heldQuantity")))
    per_pack = max(1, _int(raw.get("unitsPerPack"), 1))
    vendor_id = _text(raw.get("preferredVendorId")) or _text(raw.get("lastVendorId"))
    vendor = vendors.get(vendor_id, {})
    pid = _text(raw.get("id"))
    added = _to_dt(raw.get("createdAt"))
    here = local_day(now)
    age = max(0, (here - local_day(added)).days) if added else None

    by_day: Dict[int, List[int]] = defaultdict(lambda: [0, 0])
    lately, last, times = 0, None, 1
    for m in moves:
        ago = (here - local_day(m.at)).days
        if ago < 0:
            continue
        if m.kind == "unit_conversion" and m.factor > 1:
            # From boxes to pieces: nothing came or went, and what was sold before that
            # as 5 is 50 now.
            times *= m.factor
            continue
        sold = m.units * times if m.kind == "stock_out" else 0
        by_day[ago][0] += sold
        by_day[ago][1] += m.change * times
        if sold and ago < WINDOW_DAYS:
            lately += sold
        if sold and (last is None or ago < last):
            last = ago
    limit = max(0, _int(raw.get("lowStockThreshold"), demand.UNTOUCHED_LIMIT))
    lead = max(0, _int(vendor.get("leadTimeDays")))
    # A product can have moves from before it says it was added (imports do that).
    known = min(shop_days, max(age if age is not None else shop_days, max(by_day, default=0)))
    sold, had = demand.days_of({k: (v[0], v[1]) for k, v in by_day.items()}, quantity, known)
    d = demand.judge(
        sold, had, max(0, quantity - held), lead_days=lead, limit=limit, usual_limit=usual_limit, on_the_way=coming, pack=per_pack,
    )
    days_left = 0.0 if quantity <= held else round((quantity - held) / d.per_day, 1) if d.per_day > 0 else 999.0

    fact = ProductFact(
        id=pid,
        barcode=_text(raw.get("barcode")) or pid,
        name=" ".join(_text(raw.get("name"), "Unnamed Product").split()),
        category=_text(raw.get("categoryName"), "General"),
        brand=_text(raw.get("company")),
        size=_text(raw.get("size")),
        # `unit` only fills in for products written before `baseUnit` existed.
        unit=_text(raw.get("baseUnit")) or _text(raw.get("unit"), "pcs"),
        pack_unit=_text(raw.get("packUnit")) if per_pack > 1 else "",
        units_per_pack=per_pack,
        quantity=quantity,
        held_quantity=held,
        available_qty=max(0, quantity - held),
        on_the_way=coming,
        min_threshold=limit,
        cost_price=round(_num(raw.get("costPrice")), 4),
        selling_price=round(_num(raw.get("sellingPrice")), 4),
        mrp=max(0.0, _num(raw.get("mrp"))),
        tax_rate=_cost(raw.get("taxRate")),
        location=max(shelves, key=lambda k: shelves[k]) if shelves else "",
        location_quantities=shelves,
        vendor_id=vendor_id,
        vendor_name=_text(raw.get("preferredVendorName")) or _text(vendor.get("name")),
        lead_time_days=lead,
        age_days=age,
        units_out_window=lately,
        daily_burn_rate=round(d.per_day, 4),
        days_of_supply=days_left,
        days_since_last_sale=last,
        reorder_point=d.buy_at,
        suggested_reorder_qty=d.quantity,
        needs_reorder=d.buy_now,
    )
    if fact.quantity <= 0 or d.per_day > 0 and d.buy_now:
        fact.health = "at_risk"
    elif d.per_day <= 0 or last is None or last >= NOT_SELLING_DAYS:
        fact.health = "dead_stock" if age is None or age >= NEW_DAYS else "optimal"
    elif days_left > TOO_MUCH_DAYS and quantity > TOO_MUCH_UNITS:
        fact.health = "overstocked"
    return fact


def batch_from(raw: Dict[str, Any]) -> BatchFact:
    return BatchFact(
        id=_text(raw.get("id")),
        product_id=_text(raw.get("productId")),
        product_name=_text(raw.get("productName")),
        batch_number=_text(raw.get("batchNumber")),
        expiry_date=_to_dt(raw.get("expiryDate")),
        quantity=max(0, _int(raw.get("quantity"))),
        status=_text(raw.get("status"), "active").lower(),
    )


# --- bills. Every rule here has its twin in lib/services/profit_loss_summary.dart ---


def _goods(doc: Dict[str, Any]) -> List[Dict[str, Any]]:
    return [i for i in doc.get("items") or [] if isinstance(i, dict) and _int(i.get("quantity")) > 0]


def _line_price(item: Dict[str, Any]) -> float:
    off = min(100.0, max(0.0, _num(item.get("discountPercent"))))
    return _int(item.get("quantity")) * _num(item.get("unitPrice")) * (1 - off / 100)


def _charged_tax(doc: Dict[str, Any]) -> bool:
    """Older bills did not say whether tax was on. One with rates and no tax was made with it off."""
    if not _flag(doc.get("taxEnabled"), True):
        return False
    tax = _num(doc.get("totalTax"))
    net = _num(doc.get("subtotal")) - _num(doc.get("totalDiscount"))
    if tax > 0 or (net - tax if _flag(doc.get("taxInclusive"), False) else net) <= 0:
        return True
    return not any(_num(i.get("taxRate")) > 0 and _line_price(i) > 0 for i in doc.get("items") or [] if isinstance(i, dict))


def _rate(doc: Dict[str, Any], item: Dict[str, Any]) -> float:
    return _num(item.get("taxRate")) if _charged_tax(doc) else 0.0


def _before_tax(doc: Dict[str, Any], item: Dict[str, Any], amount: float) -> float:
    rate = _rate(doc, item)
    return amount / (1 + rate / 100) if _flag(doc.get("taxInclusive"), False) and rate > 0 else amount


def _records_tax(doc: Dict[str, Any]) -> bool:
    return _flag(doc.get("taxInclusive"), False) or _num(doc.get("totalTax")) > 0 or any(
        _num(i.get("taxRate")) > 0 for i in doc.get("items") or [] if isinstance(i, dict)
    )


def _value_share(note: Dict[str, Any], bill: Optional[Dict[str, Any]], product_id: str = "") -> float:
    """How much of a credit note's price was value, for notes that do not say tax was in it."""
    if bill is None or _records_tax(note) or not _flag(bill.get("taxInclusive"), False):
        return 1.0
    price = value = 0.0
    for line in _goods(bill):
        if product_id and _text(line.get("productId")) != product_id:
            continue
        price += _line_price(line)
        value += _before_tax(bill, line, _line_price(line))
    return value / price if price > 0 else 1.0


def _lines_of(doc: Dict[str, Any], bill: Optional[Dict[str, Any]], costs_include_tax: bool, at: datetime) -> List[SaleLine]:
    """What a sales bill sold, or a credit note took back."""
    note = _text(doc.get("invoiceType"), "sales") == "creditNote"
    sign = -1 if note else 1
    goods, off = _goods(doc), _num(doc.get("invoiceDiscount"))
    whole = sum(_line_price(i) for i in goods)
    share = min(1.0, max(0.0, (whole - off) / whole)) if off > 0 and whole > 0 else 1.0
    base = {"at": at, "day": local_day(at), "bill": _text(doc.get("id"))}
    if note and not goods:
        credited = _num(doc.get("subtotal")) or _num(doc.get("grandTotal"))
        back = credited - _num(doc.get("totalTax")) if _flag(doc.get("taxInclusive"), False) else credited * _value_share(doc, bill)
        return [SaleLine(product_id="", name="Money given back", units=0, paid=-_num(doc.get("grandTotal")), profit=-back, **base)] if back > 0 else []
    out = []
    for item in goods:
        pid, n = _text(item.get("productId")), _int(item.get("quantity"))
        value = _before_tax(doc, item, _line_price(item)) * share
        rate = _rate(doc, item)
        paid = value * (1 + rate / 100)
        if note:
            value *= _value_share(doc, bill, pid)
            if not _records_tax(doc):
                sold = next((i for i in _goods(bill or {}) if _text(i.get("productId")) == pid), None)
                rate = _rate(bill or {}, sold) if sold else 0.0
                paid = _line_price(item) * share
        cost = _cost(item.get("unitCostAtSale"))
        if cost is not None:
            cost = cost * n / (1 + rate / 100) if costs_include_tax and rate > 0 else cost * n
        out.append(SaleLine(
            product_id=pid, name=_text(item.get("productName")), units=sign * n, paid=sign * paid,
            profit=None if cost is None else sign * (value - cost), free=cost == 0 and bool(pid), place=_text(item.get("location")), **base,
        ))
    return out


def told_apart(customers: Iterable[Dict[str, Any]]) -> Dict[str, str]:
    """{id: name} of the customers who share a name, with the end of their phone number.

    Two called Ramesh are two people: money from one must not go on the other's bill."""
    rows = [(_text(c.get("id")), _text(c.get("name")), re.sub(r"\D", "", _text(c.get("phone")))[-4:]) for c in customers]
    shared = {name for name, n in Counter(name.lower() for _, name, _ in rows if name).items() if n > 1}
    out: Dict[str, str] = {}
    for at, (id_, name, phone) in enumerate(rows, 1):
        if name.lower() in shared:
            told = f"{name} ({phone or at})"
            out[id_] = told if told not in out.values() else f"{name} ({phone}-{at})"
    return out


def invoice_from(
    raw: Dict[str, Any], names: Dict[str, str], bills: Dict[str, Dict[str, Any]], costs_include_tax: bool, apart: Optional[Dict[str, str]] = None,
) -> InvoiceFact:
    kind, status = _text(raw.get("invoiceType"), "sales"), _text(raw.get("status"), "draft")
    purchase = kind in {"purchase", "debitNote"}
    party_id = _text(raw.get("vendorId" if purchase else "customerId"))
    apart = apart or {}
    # The name they have now: a customer who was renamed still owes what is on the old bills.
    party = apart.get(party_id) or names.get(party_id) or _text(raw.get("vendorName" if purchase else "customerName"))
    at = _to_dt(raw.get("invoiceDate"))
    owing = 0.0
    if status not in NOT_A_SALE and kind in {"sales", "purchase"}:
        owing = _num(raw.get("grandTotal")) - _num(raw.get("amountPaid")) - _num(raw.get("creditedAmount"))
        owing = 0.0 if owing <= 0.01 else round(owing, 2)
    fact = InvoiceFact(
        id=_text(raw.get("id")), number=_text(raw.get("invoiceNumber")), kind=kind, status=status, party_id=party_id,
        party=party, total=round(_num(raw.get("grandTotal")), 2), owing=owing, due=_to_dt(raw.get("dueDate")), at=at,
        credited_invoice=_text(raw.get("linkedSalesOrderId")) if kind == "creditNote" else "",
    )
    for paid in raw.get("payments") or []:
        when = _to_dt(paid.get("date")) if isinstance(paid, dict) else None
        if when is not None and _num(paid.get("amount")):
            fact.payments.append((local_day(when), _num(paid.get("amount")), _text(paid.get("method"), "cash")))
    if kind in {"sales", "creditNote"} and fact.counts and at is not None:
        bill = bills.get(fact.credited_invoice)
        fact.lines = _lines_of(raw, bill, costs_include_tax, at)
        who_id, who = party_id, party
        if bill is not None:
            who_id = _text(bill.get("customerId")) or who_id
            who = apart.get(who_id) or names.get(who_id) or _text(bill.get("customerName")) or who
        for line in fact.lines:
            line.customer_id, line.customer = (who_id, who) if who_id else ("", "")
    return fact


# The same words as in lib/utils/gone_without_bill.dart: goods that left a shelf and were not sold.
_NOT_SOLD = re.compile(
    r"^(Cancelled (PO|BILL) #|Supplier Return #|Assembly (build|unbuild)\b|Used in job work\b|Service job\b"
    r"|Used in the shop\b|Given free\b|Back to the supplier\b)",
    re.IGNORECASE,
)
_SOLD = re.compile(r"^(sold|sale|bika|becha)\b", re.IGNORECASE)


def may_be_a_sale(m: Move) -> bool:
    reason = m.reason.strip()
    if _NOT_SOLD.match(reason):
        return False
    # Goods that go out to a supplier are given back, unless it says otherwise.
    return not m.vendor_id or bool(_SOLD.match(reason))


def loose_sales_from(moves: Iterable[Move], bill_numbers: set, prices: Dict[str, float]) -> List[SaleLine]:
    """Goods taken out of stock without a bill, at the selling price of today."""
    out = []
    for m in moves:
        if m.kind != "stock_out" or m.reason.startswith(_UNDO) or not may_be_a_sale(m):
            continue
        said = _BILL_IN_REASON.search(m.reason)
        if said and said[1].strip().lower() in bill_numbers:
            continue
        paid = prices.get(m.product_id, 0.0) * m.units
        out.append(SaleLine(
            at=m.at, day=local_day(m.at), product_id=m.product_id, name=m.name, units=m.units, paid=paid,
            profit=None if m.unit_cost is None else paid - m.unit_cost * m.units, free=m.unit_cost == 0, place=m.place,
        ))
    return out


# ---------------------------------------------------------------------------
# Reading the database
# ---------------------------------------------------------------------------


# All that is used of a bill. A shop has thousands, and they are kept in memory.
_BILL_FIELDS = [
    "invoiceNumber", "invoiceType", "status", "customerId", "customerName", "vendorId", "vendorName", "invoiceDate", "dueDate", "items", "payments",
    "subtotal", "totalDiscount", "invoiceDiscount", "totalTax", "taxEnabled", "taxInclusive", "grandTotal", "amountPaid", "creditedAmount", "linkedSalesOrderId",
]


def _docs(query: Any) -> List[Dict[str, Any]]:
    return [{**(doc.to_dict() or {}), "id": doc.id} for doc in query.stream()]


@dataclass
class _Past:
    """The moves and bills of a shop from before the last few days, as they were read at [at].

    They are nine tenths of what a shop is made of and hardly ever change. What people ask
    about, the stock, the prices, who owes what, is never taken from here.
    """

    at: datetime
    moves: Dict[str, Dict[str, Any]]
    bills: Dict[str, Dict[str, Any]]
    older: List[Dict[str, Any]] = field(default_factory=list)


def _read_database(company: Any, now: datetime, past: Optional[_Past] = None) -> Tuple[Dict[str, Any], List[str]]:
    """Every collection of a shop at once: ({name: documents}, what went wrong).

    With [past], only what is new of the moves and bills is read, and what was changed since.
    """
    from google.cloud.firestore_v1.base_query import FieldFilter

    def where(name: str, field_: str, op: str, value: Any) -> Any:
        return company.collection(name).where(filter=FieldFilter(field_, op, value))

    # A phone that was without internet sends its sales later, with the time they were made.
    recent = now - timedelta(days=RECENT_DAYS)
    since = recent if past else now - timedelta(days=MOVES_DAYS + 1)
    bills_since = recent if past else now - timedelta(days=BILL_DAYS)
    jobs = {
        "company": lambda: company.get().to_dict() or {},
        "products": lambda: _docs(company.collection("products").limit(MAX_PRODUCTS)),
        # Only the fields that are used: a busy shop has thousands of these.
        "transactions": lambda: _docs(
            where("transactions", "date", ">=", since).order_by("date", direction="DESCENDING").limit(MAX_MOVES)
            .select(["productId", "productName", "type", "quantity", "quantityDelta", "date", "reason", "location", "unitCostAtSale", "vendorId", "factor"])
        ),
        "invoices": lambda: _docs(
            where("invoices", "invoiceDate", ">=", bills_since)
            .order_by("invoiceDate", direction="DESCENDING").limit(MAX_BILLS).select(_BILL_FIELDS)
        ),
        "unpaid": lambda: _docs(where("invoices", "status", "in", list(UNPAID)).limit(MAX_BILLS).select(_BILL_FIELDS)),
        "customers": lambda: _docs(company.collection("customers").select(["name", "phone"]).limit(MAX_PRODUCTS)),
        "vendors": lambda: _docs(company.collection("vendors").select(["name", "phone", "leadTimeDays"]).limit(1000)),
        "categories": lambda: _docs(company.collection("categories").select(["name", "parentId"]).limit(500)),
        "batches": lambda: _docs(where("batches", "quantity", ">", 0).limit(MAX_PRODUCTS)),
        "purchaseOrders": lambda: _docs(where("purchaseOrders", "status", "in", ["sent", "partial", "draft"]).limit(500)),
    }
    if not past:
        # Whether anything was written down before that at all.
        jobs["older"] = lambda: _docs(where("transactions", "date", "<", since).limit(1).select(["date"]))
    if past:
        jobs["changed"] = lambda: _docs(where("invoices", "updatedAt", ">=", past.at - timedelta(minutes=10)).limit(MAX_BILLS).select(_BILL_FIELDS))
    found: Dict[str, Any] = {}
    trouble: List[str] = []
    with ThreadPoolExecutor(max_workers=len(jobs)) as pool:
        waiting = {name: pool.submit(job) for name, job in jobs.items()}
        for name, job in waiting.items():
            try:
                found[name] = job.result()
            except Exception as exc:
                trouble.append(f"{name}: {type(exc).__name__}: {str(exc)[:120]}")
                found[name] = {} if name == "company" else []
    if past:
        _add_past(company, found, past, trouble)
    return found, trouble


def _add_past(company: Any, found: Dict[str, Any], past: _Past, trouble: List[str]) -> None:
    """Puts the older moves and bills back in, under what was read now."""
    moves = {**past.moves, **{d["id"]: d for d in found["transactions"]}}
    newer = {d["id"]: d for name in ("changed", "invoices", "unpaid") for d in found.pop(name, []) or []}
    unpaid = {id_ for id_, d in newer.items() if _text(d.get("status")) in UNPAID}
    # Was unpaid then and is not among the unpaid now: paid, cancelled or gone. One look at each.
    settled = [id_ for id_, d in past.bills.items() if _text(d.get("status")) in UNPAID and id_ not in unpaid and id_ not in newer]
    if settled:
        try:
            for snap in db.client().get_all([company.collection("invoices").document(id_) for id_ in settled], field_paths=_BILL_FIELDS):
                newer[snap.id] = {**(snap.to_dict() or {}), "id": snap.id} if snap.exists else {}
        except Exception as exc:
            trouble.append(f"invoices: {type(exc).__name__}: {str(exc)[:120]}")
    bills = {id_: d for id_, d in {**past.bills, **newer}.items() if d}
    found["transactions"], found["invoices"], found["unpaid"], found["older"] = list(moves.values()), list(bills.values()), [], past.older


def load_expenses(facts: "InventoryFacts") -> None:
    """Puts what the shop spent into [facts]. Few ask, so it is not read every time."""
    if facts.expenses is not None:
        return
    company = db.company(facts.company_id)
    if company is None:
        rows = local_shop.shop(facts.company_id).get("expenses") or []
    else:
        try:
            from google.cloud.firestore_v1.base_query import FieldFilter

            rows = _docs(company.collection("expenses").where(filter=FieldFilter("expenseDate", ">=", _now() - timedelta(days=BILL_DAYS))).limit(MAX_BILLS))
        except Exception as exc:
            print(f"[facts] {facts.company_id}: expenses: {type(exc).__name__}")
            return
    found = []
    for row in rows:
        when = _to_dt(row.get("expenseDate"))
        if when is not None:
            head = expenses.TITLE.get(_text(row.get("category"))) or _text(row.get("customCategory"), "Other")
            found.append(ExpenseFact(local_day(when), head, _num(row.get("amount")) + _num(row.get("taxAmount")), _text(row.get("status")) == "paid"))
    facts.expenses = found


def facts_from(company_id: str, raw: Dict[str, Any], now: datetime, version: int = 0) -> InventoryFacts:
    """Everything known about a shop, from its documents."""
    company = raw.get("company") or {}
    settings = company.get("settings") if isinstance(company.get("settings"), dict) else {}
    billing = settings.get("billing") if isinstance(settings.get("billing"), dict) else {}
    includes = billing.get("costIncludesTax")
    called = place_names.PlaceNames(settings)
    raw = called.read(raw)
    vendors = {_text(v.get("id")): v for v in raw.get("vendors") or []}

    moves = moves_from(raw.get("transactions") or [])
    here = local_day(now)
    newest = sorted(((_to_dt(t.get("date")) or now, at) for at, t in enumerate(raw.get("transactions") or [])), reverse=True)[:PLAN_MOVES]
    cut = len(newest) == PLAN_MOVES
    planned = moves_from([raw["transactions"][at] for _, at in newest]) if cut else moves
    by_product: Dict[str, List[Move]] = defaultdict(list)
    for m in planned:
        by_product[m.product_id].append(m)
    usual = max(0, _int(settings.get("lowStockDefault"), demand.UNTOUCHED_LIMIT))
    # Before the first change nobody wrote anything down, so a day without a sale says
    # nothing. Of the oldest day in a cut history the morning is missing.
    oldest = max(((here - local_day(when)).days for when, _ in newest), default=0) - (1 if cut else 0)
    shop_days = max(0, min(MOVES_DAYS, MOVES_DAYS if raw.get("older") and not cut else oldest))
    coming: Dict[str, int] = defaultdict(int)
    drafted: Dict[str, int] = defaultdict(int)
    for order in raw.get("purchaseOrders") or []:
        due = _to_dt(order.get("expectedDate"))
        forgotten = due is not None and (here - local_day(due)).days > demand.FORGOTTEN_ORDER_DAYS
        if _text(order.get("status")) in {"sent", "partial"} and not forgotten:
            for item in order.get("items") or []:
                left = _int(item.get("quantity")) - _int(item.get("receivedQuantity"))
                coming[_text(item.get("productId"))] += max(0, left)
        elif _text(order.get("status")) == "draft" and not forgotten:
            for item in order.get("items") or []:
                drafted[_text(item.get("productId"))] += max(0, _int(item.get("quantity")))
    products = [
        product_from(p, by_product.get(_text(p.get("id")), []), vendors, coming.get(_text(p.get("id")), 0), shop_days, now, usual)
        for p in raw.get("products") or []
    ]
    big = big_categories(raw.get("categories") or [])
    for product, p in zip(products, raw.get("products") or []):
        product.drafted = drafted.get(product.id, 0)
        product.big_category = big.get(_text(p.get("categoryId")), "")

    documents = {_text(i.get("id")): i for i in [*(raw.get("unpaid") or []), *(raw.get("invoices") or [])]}
    names = {_text(c.get("id")): _text(c.get("name")) for c in [*(raw.get("customers") or []), *vendors.values()]}
    apart = told_apart(raw.get("customers") or [])
    invoices = [invoice_from(d, names, documents, bool(includes), apart) for d in documents.values()]
    numbers = {i.number.lower() for i in invoices if i.is_sale and i.number}
    return InventoryFacts(
        company_id=company_id,
        version=version,
        generated_at=time.time(),
        products=products,
        batches=[batch_from(b) for b in raw.get("batches") or []],
        invoices=invoices,
        loose_sales=loose_sales_from(moves, numbers, {p.id: p.selling_price for p in products}),
        arrivals=[Arrival(local_day(m.at), m.product_id, m.name, m.units) for m in moves if m.kind == "stock_in" and not m.reason.startswith(_UNDO)],
        customers=[
            {"id": _text(c.get("id")), "name": apart.get(_text(c.get("id"))) or _text(c.get("name")), "called": _text(c.get("name")), "phone": _text(c.get("phone"))}
            for c in raw.get("customers") or []
        ],
        vendors=[{"id": k, "name": _text(v.get("name")), "phone": _text(v.get("phone"))} for k, v in vendors.items()],
        categories=[
            {"id": _text(c.get("id")), "name": _text(c.get("name"))} for c in raw.get("categories") or [] if _text(c.get("name"))
        ],
        configured_locations=[str(v).strip() for v in settings.get("locations") or [] if str(v).strip()],
        places_before=called.before,
        currency=_text(billing.get("currencySymbol"), money.DEFAULT_SYMBOL),
        costs_include_tax=includes if isinstance(includes, bool) else None,
    ).index()


# ---------------------------------------------------------------------------
# Keeping it for a moment
# ---------------------------------------------------------------------------


class FactStore:
    """One snapshot per shop, kept for a short while."""

    def __init__(self, ttl_seconds: float = TTL_SECONDS):
        self.ttl = ttl_seconds
        self._lock = threading.RLock()
        self._cache: Dict[str, InventoryFacts] = {}
        self._versions: Dict[str, int] = {}
        self._past: "OrderedDict[str, _Past]" = OrderedDict()
        # One load per shop at a time, and when the last one began.
        self._gates: Dict[str, threading.Lock] = {}
        self._began: Dict[str, float] = {}

    def bump(self, company_id: str) -> int:
        """Forget a shop's snapshot after something was changed."""
        cid = self._cid(company_id)
        with self._lock:
            self._versions[cid] = self._versions.get(cid, 0) + 1
            self._cache.pop(cid, None)
            return self._versions[cid]

    @staticmethod
    def _cid(company_id: Optional[str]) -> str:
        return (company_id or "default").strip() or "default"

    def get(self, company_id: Optional[str] = "default", force: bool = False) -> InventoryFacts:
        """The shop's snapshot, read when there is no fresh one.

        A shop is large, so people who arrive together share one reading. With
        `force`, only one that began after this call will do: an earlier one may
        be from before the change the caller wants to see.
        """
        cid = self._cid(company_id)
        asked = time.monotonic()
        with self._lock:
            cached = None if force else self._fresh(cid)
            if cached:
                return cached
            gate = self._gates.setdefault(cid, threading.Lock())
        with gate:
            with self._lock:
                cached = self._fresh(cid)
                if cached and (not force or self._began.get(cid, 0.0) >= asked):
                    return cached
                began, version = time.monotonic(), self._versions.get(cid, 0)
            facts = self._build(cid, version)
            with self._lock:
                for old in [c for c in self._cache if self._fresh(c) is None]:
                    del self._cache[old]
                # Changed while it was being read: this caller gets it, nobody after.
                if self._versions.get(cid, 0) == version:
                    self._cache[cid] = facts
                    self._began[cid] = began
            return facts

    def _fresh(self, cid: str) -> Optional[InventoryFacts]:
        cached = self._cache.get(cid)
        # What could not be read may be there again in a moment.
        ttl = min(self.ttl, TROUBLE_SECONDS) if cached and cached.warnings else self.ttl
        return cached if cached and time.time() - cached.generated_at < ttl else None

    def _build(self, company_id: str, version: int) -> InventoryFacts:
        now = _now()
        company = db.company(company_id)
        if company is None:
            return _with(facts_from(company_id, local_shop.shop(company_id), now, version), True, [])
        with self._lock:
            past = self._past.get(company_id)
        if past is not None and now - past.at > timedelta(seconds=PAST_SECONDS):
            past = None
        raw, trouble = _read_database(company, now, past)
        for line in trouble:
            print(f"[facts] {company_id}: {line}")
        if past is None and not trouble:
            self._keep_past(company_id, raw, now)
        bills = not any(line.startswith(("invoices:", "unpaid:", "changed:")) for line in trouble)
        facts = _with(facts_from(company_id, raw, now, version), bills, trouble)
        facts.products_loaded = not any(line.startswith("products:") for line in trouble)
        facts.closed = plan_limits.closed(db.client(), raw.get("company") or {})
        return facts

    def _keep_past(self, company_id: str, raw: Dict[str, Any], now: datetime) -> None:
        old = now - timedelta(days=RECENT_DAYS)
        with self._lock:
            self._past[company_id] = _Past(
                now,
                {d["id"]: d for d in raw["transactions"] if (_to_dt(d.get("date")) or now) < old},
                {d["id"]: d for d in [*raw["unpaid"], *raw["invoices"]] if (_to_dt(d.get("invoiceDate")) or now) < old},
                raw.get("older") or [],
            )
            self._past.move_to_end(company_id)
            while len(self._past) > MOST_PASTS:
                self._past.popitem(last=False)


def _with(facts: InventoryFacts, bills_loaded: bool, warnings: List[str]) -> InventoryFacts:
    facts.bills_loaded, facts.warnings = bills_loaded, warnings
    return facts


fact_store = FactStore()
