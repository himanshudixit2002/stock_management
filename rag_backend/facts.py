"""
Fact layer — the single source of truth the AI reasons over.

Pulls products, a rolling window of stock transactions, and vendors straight
from Firestore, then derives *real* demand statistics from the transaction
ledger (burn rate, demand sigma, days of cover, dead stock, available-to-promise).

The derived math intentionally mirrors
`lib/services/report_analytics_service.dart::computeInventoryHealthForecasts`
so the assistant and the app's Reports screen can never disagree.

Every snapshot carries a `version` stamp. Any write bumps it, which invalidates
every cached answer for that company without relying on TTL guesswork.
"""

from __future__ import annotations

import hashlib
import math
import os
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field, asdict
from datetime import date, datetime, timedelta, timezone
from typing import Any, Dict, List, Optional, Tuple
from zoneinfo import ZoneInfo

import money
import units

DEFAULT_TZ = ZoneInfo(os.environ.get("APP_TIMEZONE", "Asia/Kolkata"))


def _local_date(dt: datetime, tz: ZoneInfo = DEFAULT_TZ) -> date:
    aware = dt if dt.tzinfo is not None else dt.replace(tzinfo=timezone.utc)
    return aware.astimezone(tz).date()

WINDOW_DAYS = int(os.environ.get("FACTS_WINDOW_DAYS", "90"))
RECENT_DAYS = int(os.environ.get("FACTS_RECENT_DAYS", "30"))
TTL_SECONDS = float(os.environ.get("FACTS_TTL_SECONDS", "45"))
MAX_PRODUCTS = int(os.environ.get("FACTS_MAX_PRODUCTS", "2000"))
MAX_TRANSACTIONS = int(os.environ.get("FACTS_MAX_TRANSACTIONS", "20000"))
MAX_BATCHES = int(os.environ.get("FACTS_MAX_BATCHES", "4000"))
DEFAULT_LEAD_TIME_DAYS = int(os.environ.get("DEFAULT_LEAD_TIME_DAYS", "3"))
EXPIRY_SOON_DAYS = int(os.environ.get("FACTS_EXPIRY_SOON_DAYS", "30"))

# Service-level factor for statistical safety stock (1.65 ~ 95% fill rate).
SERVICE_Z = float(os.environ.get("SERVICE_LEVEL_Z", "1.65"))

# Health quadrant thresholds — kept in lockstep with the Dart implementation.
AT_RISK_DAYS = 14.0
OVERSTOCKED_DAYS = 90.0
OVERSTOCKED_MIN_QTY = 15

# Below this share of the catalog showing any movement, the ledger cannot tell
# "genuinely not selling" apart from "not being recorded". Calling a product
# dead stock on that basis is an inference the data does not support, so those
# products are marked `no_history` instead.
MIN_HISTORY_COVERAGE = float(os.environ.get("MIN_HISTORY_COVERAGE", "0.05"))

_OUT_TYPES = {"stock_out", "damage"}
_IN_TYPES = {"stock_in"}
MAX_INVOICES = int(os.environ.get("FACTS_MAX_INVOICES", "5000"))
MAX_CUSTOMERS = int(os.environ.get("FACTS_MAX_CUSTOMERS", "5000"))
LOW_MARGIN_PCT = float(os.environ.get("FACTS_LOW_MARGIN_PCT", "20"))
DEAD_STOCK_DEFAULT_DAYS = int(os.environ.get("FACTS_DEAD_STOCK_DAYS", "90"))


def _now() -> datetime:
    return datetime.now(timezone.utc)


def _to_dt(value: Any) -> Optional[datetime]:
    """Coerce a Firestore timestamp / datetime / epoch into an aware datetime."""
    if value is None:
        return None
    if isinstance(value, datetime):
        return value if value.tzinfo else value.replace(tzinfo=timezone.utc)
    if isinstance(value, (int, float)):
        # Firestore never stores epoch ints for dates, but imports sometimes do.
        seconds = value / 1000.0 if value > 1e11 else float(value)
        try:
            return datetime.fromtimestamp(seconds, tz=timezone.utc)
        except (OverflowError, OSError, ValueError):
            return None
    to_datetime = getattr(value, "to_datetime", None)
    if callable(to_datetime):
        try:
            dt = to_datetime()
            return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)
        except Exception:
            return None
    if isinstance(value, str) and value.strip():
        raw = value.strip().replace("Z", "+00:00")
        try:
            dt = datetime.fromisoformat(raw)
            return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)
        except ValueError:
            try:
                dt = datetime.strptime(raw[:10], "%Y-%m-%d")
                return dt.replace(tzinfo=timezone.utc)
            except ValueError:
                return None
    return None


def _optional_cost(value: Any) -> Optional[float]:
    """Historical unit cost. Missing or non-finite stays None — never coerced to 0."""
    if value is None or isinstance(value, bool):
        return None
    if isinstance(value, (int, float)):
        cost = float(value)
        if not math.isfinite(cost):
            return None
        return 0.0 if cost < 0 else cost
    if isinstance(value, str) and value.strip():
        try:
            cost = float(value.strip())
        except (ValueError, OverflowError):
            return None
        if not math.isfinite(cost):
            return None
        return 0.0 if cost < 0 else cost
    return None


def realized_margin_from_invoices(invoices: List[Dict[str, Any]]) -> Dict[str, Any]:
    """Gross margin from sales invoice lines that froze cost at sale.

    Lines with no ``unitCostAtSale`` are excluded. A recorded 0 is kept, because
    a genuine zero-cost line is not the same fact as an unknown historical cost.

    Revenue is before tax. A bill marked ``taxInclusive`` has tax inside its
    prices, so that is taken out, as lib/utils/invoice_tax_split.dart does.
    """
    revenue = 0.0
    cost = 0.0
    included = 0
    excluded = 0
    for doc in invoices:
        kind = _text(doc.get("invoiceType"), "sales")
        status = _text(doc.get("status"), "sent").lower()
        if kind not in ("", "sales") or status in ("draft", "cancelled", "refunded"):
            continue
        raw_lines = [
            item
            for item in (doc.get("items") or [])
            if isinstance(item, dict) and _int(item.get("quantity")) > 0
        ]
        if not raw_lines:
            continue
        line_nets = [
            max(0.0, _num(item.get("unitPrice")))
            * (1.0 - min(100.0, max(0.0, _num(item.get("discountPercent")))) / 100.0)
            * _int(item.get("quantity"))
            for item in raw_lines
        ]
        inv_net_total = sum(line_nets)
        inv_discount = max(0.0, _num(doc.get("invoiceDiscount")))
        # Allocate invoice-level discount proportionally across all lines so
        # excluding legacy lines never dumps the whole discount onto known-cost lines.
        scale = (
            max(0.0, inv_net_total - inv_discount) / inv_net_total
            if inv_discount > 0 and inv_net_total > 0
            else 1.0
        )
        tax_inside = _flag(doc.get("taxInclusive"), False) and _flag(doc.get("taxEnabled"), True)
        for item, line_net in zip(raw_lines, line_nets):
            qty = _int(item.get("quantity"))
            frozen = _optional_cost(item.get("unitCostAtSale"))
            if frozen is None:
                excluded += 1
                continue
            tax_rate = max(0.0, _num(item.get("taxRate"))) if tax_inside else 0.0
            revenue += line_net / (1.0 + tax_rate / 100.0) * scale
            cost += frozen * qty
            included += 1
    profit = revenue - cost
    return {
        "realized_revenue": round(revenue, 2),
        "realized_cogs": round(cost, 2),
        "realized_margin": round(profit, 2),
        "realized_margin_pct": round((profit / revenue) * 100, 1) if revenue else 0.0,
        "realized_margin_lines": included,
        "realized_margin_excluded_legacy_lines": excluded,
        "realized_margin_note": (
            f"{excluded} older sale line(s) have no cost recorded at the time of "
            "sale and are left out of realized margin. A missing cost is unknown, "
            "not zero."
            if excluded
            else ""
        ),
    }


def _num(value: Any, default: float = 0.0) -> float:
    if isinstance(value, bool):
        return default
    if isinstance(value, (int, float)):
        n = float(value)
        return n if math.isfinite(n) else default
    if isinstance(value, str):
        try:
            n = float(value.strip())
        except (ValueError, OverflowError):
            return default
        return n if math.isfinite(n) else default
    return default


def _flag(value: Any, default: bool) -> bool:
    """A stored yes/no, read the way the app's ``safeBool`` reads it."""
    if isinstance(value, str):
        return value.lower() == "true"
    if isinstance(value, int):
        return value != 0
    return default


def _int(value: Any, default: int = 0) -> int:
    return int(_num(value, float(default)))


def _text(value: Any, default: str = "") -> str:
    if value is None:
        return default
    s = str(value).strip()
    return s or default


@dataclass
class ProductFact:
    """One product, plus everything the agent needs to reason about it."""

    id: str
    barcode: str
    name: str
    category: str = "General"
    # The base unit every quantity here is counted in.
    unit: str = "pcs"
    # The pack, when it has one: "1 box = 10 pcs" is ("box", 10). One means no
    # pack, and pack_unit is then empty.
    pack_unit: str = ""
    units_per_pack: int = 1

    quantity: int = 0
    held_quantity: int = 0
    available_qty: int = 0
    min_threshold: int = 10

    cost_price: float = 0.0
    selling_price: float = 0.0

    location: str = ""
    location_quantities: Dict[str, int] = field(default_factory=dict)

    vendor_id: str = ""
    vendor_name: str = ""
    lead_time_days: int = DEFAULT_LEAD_TIME_DAYS

    # --- derived from the transaction ledger ---
    units_out_window: int = 0
    units_in_window: int = 0
    units_out_recent: int = 0
    daily_burn_rate: float = 0.0
    daily_burn_rate_recent: float = 0.0
    demand_std_dev: float = 0.0
    days_of_supply: float = 0.0
    days_of_supply_available: float = 0.0
    last_sold_at: Optional[str] = None
    days_since_last_sale: Optional[int] = None
    health: str = "optimal"

    # --- replenishment math ---
    safety_stock: int = 0
    reorder_point: int = 0
    suggested_reorder_qty: int = 0
    needs_reorder: bool = False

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
    def margin_anomaly(self) -> bool:
        """True when a margin figure would be invented rather than computed."""
        return self.cost_price == 0 or self.selling_price <= self.cost_price

    def in_packs(self, quantity: int) -> str:
        """'5 box 3 pcs' — how the app shows `quantity` of this product."""
        return units.breakdown(
            quantity, self.unit, self.pack_unit, self.units_per_pack
        )

    def to_dict(self) -> Dict[str, Any]:
        return asdict(self)

    def brief(self) -> Dict[str, Any]:
        """Compact form for LLM tool results — every field earns its tokens."""
        out: Dict[str, Any] = {
            "name": self.name,
            "barcode": self.barcode,
            "stock": self.quantity,
            "available": self.available_qty,
            "min": self.min_threshold,
            "burn_per_day": round(self.daily_burn_rate, 2),
            "days_of_cover": (
                None if self.days_of_supply >= 999 else round(self.days_of_supply, 1)
            ),
            "health": self.health,
        }
        if self.held_quantity:
            out["held"] = self.held_quantity
        if self.needs_reorder:
            out["reorder_point"] = self.reorder_point
            out["suggested_reorder_qty"] = self.suggested_reorder_qty
        if self.selling_price:
            out["price"] = round(self.selling_price, 2)
        if self.cost_price:
            out["cost"] = round(self.cost_price, 2)
        if self.margin_anomaly:
            out["margin_anomaly"] = True
        else:
            out["margin"] = round(self.unit_margin, 2)
        if self.has_pack:
            # Quantities above are in `unit`; people may ask in packs.
            out["unit"] = self.unit
            out["pack"] = f"1 {self.pack_unit} = {self.units_per_pack} {self.unit}"
            out["stock_in_packs"] = self.in_packs(self.quantity)
        return out

    def context_line(self) -> str:
        """One dense line for prompt context."""
        bits = [
            f"{self.name} (BC {self.barcode})",
            f"stock {self.quantity}",
        ]
        if self.held_quantity:
            bits.append(f"available {self.available_qty} ({self.held_quantity} held)")
        bits.append(f"min {self.min_threshold}")
        if self.daily_burn_rate > 0:
            bits.append(f"burn {self.daily_burn_rate:.2f}/day")
            if self.days_of_supply < 999:
                bits.append(f"{self.days_of_supply:.0f}d cover")
        else:
            bits.append("no sales in window")
        if self.selling_price:
            bits.append(f"price {self.selling_price:.2f}")
        if self.margin_anomaly:
            bits.append("margin unavailable")
        elif self.selling_price or self.cost_price:
            bits.append(f"margin {self.unit_margin:.2f}")
        bits.append(self.health)
        return "- " + " | ".join(bits)


@dataclass
class BatchFact:
    """One batch row from ``companies/{cid}/batches``."""

    id: str
    product_id: str
    product_name: str
    batch_number: str
    expiry_date: Optional[datetime]
    quantity: int = 0
    status: str = "active"
    location: str = ""

    @property
    def is_active(self) -> bool:
        return (self.status or "active").lower() == "active"

    def days_until_expiry(
        self, now: Optional[datetime] = None, tz: ZoneInfo = DEFAULT_TZ
    ) -> Optional[int]:
        if self.expiry_date is None:
            return None
        now = now or _now()
        return (_local_date(self.expiry_date, tz) - _local_date(now, tz)).days

    def expires_within(self, days: int, now: Optional[datetime] = None) -> bool:
        remaining = self.days_until_expiry(now)
        if remaining is None:
            return False
        return 0 <= remaining <= days

    def already_expired(self, now: Optional[datetime] = None) -> bool:
        remaining = self.days_until_expiry(now)
        return remaining is not None and remaining < 0

    def to_dict(self) -> Dict[str, Any]:
        return {
            "id": self.id,
            "product_id": self.product_id,
            "product_name": self.product_name,
            "batch_number": self.batch_number,
            "expiry_date": self.expiry_date.isoformat() if self.expiry_date else None,
            "quantity": self.quantity,
            "status": self.status,
            "location": self.location,
        }


def invoice_outstanding(raw: Dict[str, Any]) -> float:
    """Match ``InvoiceModel.outstanding``: drafts, cancelled and refunded owe nothing."""
    status = _text(raw.get("status"), "sent").lower()
    if status in {"cancelled", "draft", "refunded"}:
        return 0.0
    due = (
        _num(raw.get("grandTotal"))
        - _num(raw.get("amountPaid"))
        - _num(raw.get("creditedAmount"))
    )
    return 0.0 if due <= 0.01 else round(due, 2)


@dataclass
class InvoiceLine:
    """What one invoice sold — the edge between a customer and a product."""

    product_id: str
    product_name: str
    quantity: int


@dataclass
class InvoiceFact:
    """One invoice row from ``companies/{cid}/invoices``."""

    id: str
    invoice_number: str
    invoice_type: str
    status: str
    customer_id: str
    customer_name: str
    grand_total: float = 0.0
    amount_paid: float = 0.0
    credited_amount: float = 0.0
    outstanding: float = 0.0
    due_date: Optional[datetime] = None
    invoice_date: Optional[datetime] = None
    # Who it was bought from, on a purchase invoice.
    vendor_name: str = ""
    lines: List[InvoiceLine] = field(default_factory=list)
    # What was made on it, from the cost kept with each line. None when no line has one.
    profit: Optional[float] = None
    cost_unknown: bool = False

    @property
    def is_sales(self) -> bool:
        kind = (self.invoice_type or "sales").strip()
        return kind in {"", "sales"}

    @property
    def is_open_receivable(self) -> bool:
        return (
            self.is_sales
            and self.status not in {"cancelled", "draft", "refunded"}
            and self.outstanding > 0.01
        )

    def days_overdue(
        self, now: Optional[datetime] = None, tz: ZoneInfo = DEFAULT_TZ
    ) -> int:
        if not self.is_open_receivable or self.due_date is None:
            return 0
        now = now or _now()
        delta = (_local_date(now, tz) - _local_date(self.due_date, tz)).days
        return delta if delta > 0 else 0

    def is_overdue(self, now: Optional[datetime] = None) -> bool:
        return self.days_overdue(now) > 0

    def to_dict(self) -> Dict[str, Any]:
        return {
            "id": self.id,
            "invoice_number": self.invoice_number,
            "invoice_type": self.invoice_type,
            "status": self.status,
            "customer_id": self.customer_id,
            "customer_name": self.customer_name,
            "grand_total": self.grand_total,
            "amount_paid": self.amount_paid,
            "credited_amount": self.credited_amount,
            "outstanding": self.outstanding,
            "due_date": self.due_date.isoformat() if self.due_date else None,
        }


def derive_invoice_fact(
    raw: Dict[str, Any], customers: Optional[Dict[str, str]] = None
) -> InvoiceFact:
    customer_id = _text(raw.get("customerId") or raw.get("customer_id"))
    customer_name = _text(raw.get("customerName") or raw.get("customer_name"))
    if not customer_name and customers:
        customer_name = customers.get(customer_id, "")
    made = realized_margin_from_invoices([raw])
    return InvoiceFact(
        id=_text(raw.get("id")),
        invoice_number=_text(raw.get("invoiceNumber") or raw.get("invoice_number")),
        invoice_type=_text(raw.get("invoiceType") or raw.get("invoice_type"), "sales"),
        status=_text(raw.get("status"), "sent").lower(),
        customer_id=customer_id,
        customer_name=customer_name or customer_id or "Unknown party",
        grand_total=round(_num(raw.get("grandTotal")), 2),
        amount_paid=round(_num(raw.get("amountPaid")), 2),
        credited_amount=round(_num(raw.get("creditedAmount")), 2),
        outstanding=invoice_outstanding(raw),
        due_date=_to_dt(raw.get("dueDate") or raw.get("due_date")),
        invoice_date=_to_dt(raw.get("invoiceDate") or raw.get("invoice_date")),
        vendor_name=_text(raw.get("vendorName") or raw.get("vendor_name")),
        lines=[
            InvoiceLine(
                product_id=_text(item.get("productId") or item.get("product_id")),
                product_name=_text(item.get("productName") or item.get("product_name")),
                quantity=_int(item.get("quantity")),
            )
            for item in (raw.get("items") or [])
            if isinstance(item, dict) and _int(item.get("quantity")) > 0
        ],
        profit=made["realized_margin"] if made["realized_margin_lines"] else None,
        cost_unknown=bool(made["realized_margin_excluded_legacy_lines"]),
    )


@dataclass
class OverdueParty:
    """One customer with at least one overdue sales invoice."""

    customer_id: str
    customer_name: str
    overdue_amount: float
    invoice_count: int
    oldest_days: int
    invoices: List[InvoiceFact] = field(default_factory=list)


def derive_batch_fact(raw: Dict[str, Any]) -> BatchFact:
    status = _text(raw.get("status"), "active").lower()
    if status not in {"active", "expired", "recalled"}:
        status = "active"
    return BatchFact(
        id=_text(raw.get("id")),
        product_id=_text(raw.get("productId") or raw.get("product_id")),
        product_name=_text(raw.get("productName") or raw.get("product_name")),
        batch_number=_text(raw.get("batchNumber") or raw.get("batch_number")),
        expiry_date=_to_dt(raw.get("expiryDate") or raw.get("expiry_date")),
        quantity=max(0, _int(raw.get("quantity"))),
        status=status,
        location=_text(raw.get("location")),
    )


@dataclass
class InventoryFacts:
    company_id: str
    version: int
    generated_at: float
    window_days: int
    products: List[ProductFact] = field(default_factory=list)
    batches: List[BatchFact] = field(default_factory=list)
    invoices: List[InvoiceFact] = field(default_factory=list)
    customers: List[Dict[str, str]] = field(default_factory=list)
    source: str = "firestore"
    warnings: List[str] = field(default_factory=list)
    fingerprint: str = ""
    receivables_loaded: bool = False

    # The company's own vocabulary. Creating a product means choosing from
    # these, not inventing a category or a shelf name that no screen will
    # recognise afterwards.
    categories: List[Dict[str, str]] = field(default_factory=list)
    configured_locations: List[str] = field(default_factory=list)
    # Every saved supplier, including one added today that supplies nothing yet.
    supplier_names: List[str] = field(default_factory=list)

    # Realized sales margin from invoice lines that froze cost at sale.
    sales_margin: Dict[str, Any] = field(default_factory=dict)

    # The workspace's symbol, or empty when it could not be read.
    currency: str = ""

    _by_id: Dict[str, ProductFact] = field(default_factory=dict, repr=False)
    _by_barcode: Dict[str, ProductFact] = field(default_factory=dict, repr=False)

    def index(self) -> "InventoryFacts":
        self._by_id = {p.id: p for p in self.products if p.id}
        self._by_barcode = {p.barcode: p for p in self.products if p.barcode}
        self._apply_history_confidence()
        self.fingerprint = self._fingerprint()
        return self

    @property
    def history_coverage(self) -> float:
        """Share of the catalog with any recorded movement in the window."""
        if not self.products:
            return 0.0
        moved = sum(1 for p in self.products if p.units_out_window > 0)
        return moved / len(self.products)

    @property
    def history_is_reliable(self) -> bool:
        return self.history_coverage >= MIN_HISTORY_COVERAGE

    def _apply_history_confidence(self) -> None:
        """Downgrade `dead_stock` to `no_history` when the ledger is too sparse.

        Per-product derivation is deliberately Dart-identical and has no view of
        the catalog. This pass adds the judgement that only catalog-wide
        information can support: if almost nothing has moved, absence of
        movement is evidence about the *record keeping*, not about demand.
        """
        if self.history_is_reliable:
            return
        for p in self.products:
            if p.health == "dead_stock":
                p.health = "no_history"

    def _fingerprint(self) -> str:
        """Content hash of the inventory state.

        Deriving the cache key from *content* rather than a per-process counter
        means every Cloud Run instance agrees on it, so a stock change
        invalidates cached answers everywhere without any coordination.
        """
        digest = hashlib.sha256(self.currency.encode())
        for p in sorted(self.products, key=lambda x: x.id or x.barcode):
            # Names and links count too: answers are scoped by category, supplier
            # and shelf, so renaming one or moving stock between shelves changes
            # the answer while every total stays the same.
            shelves = ",".join(f"{k}={v}" for k, v in sorted(p.location_quantities.items()))
            digest.update(
                f"{p.id}:{p.quantity}:{p.held_quantity}:{p.min_threshold}:"
                f"{p.cost_price}:{p.selling_price}:{p.units_out_window}:"
                f"{p.name}:{p.category}:{p.vendor_name}:{p.location}:{shelves}|".encode()
            )
        for b in sorted(self.batches, key=lambda x: x.id or x.batch_number):
            expiry = b.expiry_date.isoformat() if b.expiry_date else ""
            digest.update(
                f"{b.id}:{b.batch_number}:{expiry}:{b.quantity}:{b.status}|".encode()
            )
        for inv in sorted(self.invoices, key=lambda x: x.id or x.invoice_number):
            due = inv.due_date.isoformat() if inv.due_date else ""
            digest.update(
                f"{inv.id}:{inv.status}:{inv.outstanding}:{due}:{inv.customer_id}:"
                f"{inv.customer_name}|".encode()
            )
        return digest.hexdigest()[:16]

    def by_id(self, pid: str) -> Optional[ProductFact]:
        return self._by_id.get(str(pid).strip())

    def by_barcode(self, barcode: str) -> Optional[ProductFact]:
        return self._by_barcode.get(str(barcode).strip())

    def lookup(self, key: str) -> Optional[ProductFact]:
        k = str(key or "").strip()
        if not k:
            return None
        return self._by_barcode.get(k) or self._by_id.get(k)

    # ---------------- aggregates ----------------

    @property
    def out_of_stock(self) -> List[ProductFact]:
        return [p for p in self.products if p.is_out_of_stock]

    @property
    def low_stock(self) -> List[ProductFact]:
        return [p for p in self.products if p.is_low_stock]

    @property
    def dead_stock(self) -> List[ProductFact]:
        return [p for p in self.products if p.health == "dead_stock"]

    def inconsistencies(self) -> List[Dict[str, Any]]:
        """Products whose total disagrees with the sum of their locations.

        The app reads both numbers, so a product in this state shows different
        stock on different screens. Reporting is deliberate: only a human knows
        whether the total or the shelves are the truth, so this never guesses a
        repair.
        """
        found = []
        for p in self.products:
            if not p.location_quantities:
                continue
            located = sum(p.location_quantities.values())
            if located != p.quantity:
                found.append(
                    {
                        "id": p.id,
                        "barcode": p.barcode,
                        "name": p.name,
                        "quantity": p.quantity,
                        "located_total": located,
                        "difference": p.quantity - located,
                        "locations": dict(p.location_quantities),
                    }
                )
        return sorted(found, key=lambda r: -abs(r["difference"]))

    @property
    def known_locations(self) -> List[str]:
        """Configured locations plus any already holding stock."""
        seen = {loc for loc in self.configured_locations}
        for p in self.products:
            seen.update(k for k, v in p.location_quantities.items() if k)
        return sorted(seen)

    def category_by_name(self, name: str) -> Optional[Dict[str, str]]:
        want = (name or "").strip().lower()
        if not want:
            return None
        for c in self.categories:
            if c["name"].lower() == want:
                return c
        for c in self.categories:
            if want in c["name"].lower() or c["name"].lower() in want:
                return c
        return None

    @property
    def untracked(self) -> List[ProductFact]:
        """Products with no movement, in a catalog too sparse to judge them."""
        return [p for p in self.products if p.health == "no_history"]

    @property
    def overstocked(self) -> List[ProductFact]:
        return [p for p in self.products if p.health == "overstocked"]

    @property
    def at_risk(self) -> List[ProductFact]:
        return [p for p in self.products if p.health == "at_risk"]

    @property
    def needs_reorder(self) -> List[ProductFact]:
        items = [p for p in self.products if p.needs_reorder]
        items.sort(key=lambda p: (p.days_of_supply, -p.daily_burn_rate))
        return items

    @property
    def margin_anomalies(self) -> List[ProductFact]:
        return [p for p in self.products if p.margin_anomaly]

    def expiring_soon(
        self, days: int = EXPIRY_SOON_DAYS, now: Optional[datetime] = None
    ) -> List[BatchFact]:
        """Active batches whose expiry date falls within ``days`` (inclusive)."""
        now = now or _now()
        found = [
            b
            for b in self.batches
            if b.is_active and b.quantity > 0 and b.expires_within(days, now)
        ]
        found.sort(key=lambda b: (b.expiry_date or now, b.product_name, b.batch_number))
        return found

    @property
    def has_receivables_data(self) -> bool:
        """True when this workspace has invoice rows to read."""
        return bool(self.invoices)

    def overdue_invoices(self, now: Optional[datetime] = None) -> List[InvoiceFact]:
        now = now or _now()
        found = [inv for inv in self.invoices if inv.is_overdue(now)]
        found.sort(key=lambda inv: (-inv.outstanding, -inv.days_overdue(now), inv.customer_name))
        return found

    def overdue_parties(self, now: Optional[datetime] = None) -> List[OverdueParty]:
        now = now or _now()
        grouped: Dict[str, List[InvoiceFact]] = {}
        for inv in self.overdue_invoices(now):
            key = inv.customer_id or inv.customer_name
            grouped.setdefault(key, []).append(inv)
        parties: List[OverdueParty] = []
        for key, rows in grouped.items():
            rows.sort(key=lambda inv: inv.due_date or now)
            parties.append(
                OverdueParty(
                    customer_id=rows[0].customer_id or key,
                    customer_name=rows[0].customer_name,
                    overdue_amount=round(sum(inv.outstanding for inv in rows), 2),
                    invoice_count=len(rows),
                    oldest_days=max(inv.days_overdue(now) for inv in rows),
                    invoices=rows,
                )
            )
        parties.sort(key=lambda p: (-p.overdue_amount, -p.oldest_days, p.customer_name))
        return parties

    def total_overdue(self, now: Optional[datetime] = None) -> float:
        return round(sum(inv.outstanding for inv in self.overdue_invoices(now)), 2)

    def dead_stock_in_window(self, days: int) -> List[ProductFact]:
        """Products with stock that have not sold in ``days``.

        Uses last recorded sale rather than the 90-day health flag, so a
        shopkeeper asking about 30 or 60 days gets that window. Callers must
        still honour ``history_is_reliable`` before treating the list as fact.
        """
        window = min(max(1, int(days)), max(1, int(self.window_days)))
        found = []
        for p in self.products:
            if p.quantity <= 0:
                continue
            idle = p.days_since_last_sale
            if idle is None or idle >= window:
                found.append(p)
        found.sort(key=lambda p: -p.cost_value)
        return found

    def low_margin_products(self, max_pct: float = LOW_MARGIN_PCT) -> List[ProductFact]:
        found = []
        for p in self.products:
            if p.cost_price <= 0 or p.selling_price <= 0:
                continue
            if p.selling_price <= p.cost_price:
                continue
            pct = (p.unit_margin / p.selling_price) * 100.0
            if pct < max_pct:
                found.append(p)
        found.sort(key=lambda p: (p.unit_margin / p.selling_price, p.name.lower()))
        return found

    def missing_cost_products(self) -> List[ProductFact]:
        return [p for p in self.products if p.cost_price <= 0]

    def expired_batches(self, now: Optional[datetime] = None) -> List[BatchFact]:
        now = now or _now()
        found = [
            b
            for b in self.batches
            if b.quantity > 0
            and (b.status == "expired" or (b.is_active and b.already_expired(now)))
        ]
        found.sort(key=lambda b: (b.expiry_date or now, b.product_name))
        return found

    def summary(self, *, include_invoices: bool = True) -> Dict[str, Any]:
        total_value = sum(p.stock_value for p in self.products)
        total_cost = sum(p.cost_value for p in self.products)
        held = sum(p.held_quantity for p in self.products)
        dead = self.dead_stock
        untracked = self.untracked
        out: Dict[str, Any] = {
            "total_products": len(self.products),
            "low_stock_count": len(self.low_stock),
            "out_of_stock_count": len(self.out_of_stock),
            "at_risk_count": len(self.at_risk),
            "dead_stock_count": len(dead),
            "dead_stock_value": round(sum(p.cost_value for p in dead), 2),
            "untracked_count": len(untracked),
            "history_coverage_pct": round(self.history_coverage * 100, 1),
            "history_is_reliable": self.history_is_reliable,
            "overstocked_count": len(self.overstocked),
            "reorder_count": len(self.needs_reorder),
            "held_units": held,
            "total_inventory_value": round(total_value, 2),
            "total_cost_value": round(total_cost, 2),
            "unrealized_margin": round(total_value - total_cost, 2),
            "window_days": self.window_days,
            "has_sales_history": any(p.units_out_window > 0 for p in self.products),
            "batch_count": len(self.batches),
            "expiring_soon_count": len(self.expiring_soon()),
            "expired_batch_count": len(self.expired_batches()),
            "margin_anomaly_count": len(self.margin_anomalies),
            "low_margin_count": len(self.low_margin_products()),
            "missing_cost_count": len(self.missing_cost_products()),
        }
        if include_invoices:
            out.update(
                {
                    "invoice_count": len(self.invoices),
                    "overdue_invoice_count": len(self.overdue_invoices()),
                    "overdue_party_count": len(self.overdue_parties()),
                    "total_overdue": self.total_overdue(),
                    **(self.sales_margin or realized_margin_from_invoices([])),
                }
            )
        return out

    def summary_line(self, *, include_invoices: bool = True) -> str:
        s = self.summary(include_invoices=include_invoices)
        line = (
            f"INVENTORY ({s['total_products']} SKUs): {s['low_stock_count']} low, "
            f"{s['out_of_stock_count']} out, {s['reorder_count']} below reorder point. "
            f"Retail value {s['total_inventory_value']:,.2f}, cost basis {s['total_cost_value']:,.2f}."
        )
        if include_invoices:
            if s.get("realized_margin_lines"):
                line += (
                    f" Realized margin {s['realized_margin']:,.2f} "
                    f"({s['realized_margin_pct']}%) on {s['realized_margin_lines']} sale lines "
                    f"with cost frozen at sale."
                )
            excluded = int(s.get("realized_margin_excluded_legacy_lines") or 0)
            if excluded:
                line += (
                    f" {excluded} older sale lines have unknown historical cost and are "
                    f"excluded from realized margin (unknown is not zero)."
                )
        if s["history_is_reliable"]:
            line += f" {s['dead_stock_count']} dead stock (no sales in {self.window_days}d)."
        else:
            line += (
                f" DEMAND DATA UNAVAILABLE: only {s['history_coverage_pct']}% of the catalog "
                f"has any recorded stock movement in the last {self.window_days} days, so burn "
                f"rates, days-of-cover and dead-stock judgements cannot be made. "
                f"{s['untracked_count']} SKUs have no movement recorded — that means they are "
                f"NOT BEING TRACKED, not that they are not selling. Never describe them as dead "
                f"stock or as capital being wasted, and never present this as a business risk. "
                f"If asked about demand, say the transaction history is missing and recommend "
                f"recording stock-out movements."
            )
        return line


# ---------------------------------------------------------------------------
# Derivation
# ---------------------------------------------------------------------------

def _primary_location(location_quantities: Dict[str, int]) -> str:
    if not location_quantities:
        return ""
    best, best_qty = "", -1
    for loc, qty in location_quantities.items():
        q = _int(qty)
        if q > best_qty:
            best, best_qty = str(loc), q
    return best


def _std_dev(daily: List[float]) -> float:
    n = len(daily)
    if n < 2:
        return 0.0
    mean = sum(daily) / n
    variance = sum((d - mean) ** 2 for d in daily) / (n - 1)
    return math.sqrt(max(0.0, variance))


def derive_product_fact(
    raw: Dict[str, Any],
    tx_by_product: Dict[str, List[Tuple[datetime, str, int]]],
    vendors: Dict[str, Dict[str, Any]],
    window_days: int,
    now: datetime,
) -> ProductFact:
    """Turn one raw product doc plus its transaction history into a ProductFact."""
    pid = _text(raw.get("id"))
    barcode = _text(raw.get("barcode")) or pid
    loc_qty = {
        str(k): _int(v) for k, v in (raw.get("locationQuantities") or {}).items()
    }

    quantity = _int(raw.get("quantity"))
    held = max(0, _int(raw.get("heldQuantity")))
    per_pack = max(1, _int(raw.get("unitsPerPack"), 1))

    vendor_id = _text(raw.get("preferredVendorId")) or _text(raw.get("lastVendorId"))
    vendor = vendors.get(vendor_id, {})
    lead_time = _int(vendor.get("leadTimeDays"), 0)
    if lead_time <= 0:
        lead_time = DEFAULT_LEAD_TIME_DAYS

    fact = ProductFact(
        id=pid,
        barcode=barcode,
        name=_text(raw.get("name"), "Unnamed Product"),
        category=_text(raw.get("categoryName"), "General"),
        # baseUnit is what the app counts in; the legacy `unit` only fills in
        # for products written before it existed.
        unit=_text(raw.get("baseUnit")) or _text(raw.get("unit"), "pcs"),
        pack_unit=_text(raw.get("packUnit")) if per_pack > 1 else "",
        units_per_pack=per_pack,
        quantity=quantity,
        held_quantity=held,
        available_qty=max(0, quantity - held),
        min_threshold=max(0, _int(raw.get("lowStockThreshold"), 10)),
        cost_price=round(_num(raw.get("costPrice")), 4),
        selling_price=round(_num(raw.get("sellingPrice")), 4),
        location=_primary_location(loc_qty),
        location_quantities=loc_qty,
        vendor_id=vendor_id,
        vendor_name=_text(raw.get("preferredVendorName")) or _text(vendor.get("name")),
        lead_time_days=lead_time,
    )

    # ---- demand statistics from the ledger ----
    window_start = now - timedelta(days=window_days)
    recent_start = now - timedelta(days=RECENT_DAYS)
    daily_out: Dict[int, float] = {}
    last_sold: Optional[datetime] = None

    for when, kind, qty in tx_by_product.get(pid, ()):
        if when < window_start:
            continue
        if kind in _OUT_TYPES:
            fact.units_out_window += qty
            day_index = (when - window_start).days
            daily_out[day_index] = daily_out.get(day_index, 0.0) + qty
            if when >= recent_start:
                fact.units_out_recent += qty
            if last_sold is None or when > last_sold:
                last_sold = when
        elif kind in _IN_TYPES:
            fact.units_in_window += qty

    # Matches the Dart: total out over the period / period days.
    fact.daily_burn_rate = round(fact.units_out_window / max(window_days, 1), 4)
    fact.daily_burn_rate_recent = round(fact.units_out_recent / max(RECENT_DAYS, 1), 4)

    # sigma over every day in the window, zero-days included — that is the
    # variability safety stock actually has to absorb.
    if fact.units_out_window > 0:
        series = [daily_out.get(i, 0.0) for i in range(window_days)]
        fact.demand_std_dev = round(_std_dev(series), 4)

    if last_sold is not None:
        fact.last_sold_at = last_sold.isoformat()
        fact.days_since_last_sale = max(0, (now - last_sold).days)

    if fact.daily_burn_rate > 0:
        fact.days_of_supply = round(fact.quantity / fact.daily_burn_rate, 2)
        fact.days_of_supply_available = round(
            fact.available_qty / fact.daily_burn_rate, 2
        )
    else:
        fact.days_of_supply = 999.0 if fact.quantity > 0 else 0.0
        fact.days_of_supply_available = 999.0 if fact.available_qty > 0 else 0.0

    # ---- health quadrant (same thresholds as the Reports screen) ----
    if fact.quantity <= 0 or fact.days_of_supply < AT_RISK_DAYS:
        fact.health = "at_risk"
    elif fact.units_out_window == 0:
        fact.health = "dead_stock"
    elif fact.days_of_supply > OVERSTOCKED_DAYS and fact.quantity > OVERSTOCKED_MIN_QTY:
        fact.health = "overstocked"
    else:
        fact.health = "optimal"

    # ---- replenishment ----
    sigma = fact.demand_std_dev or (fact.daily_burn_rate * 0.3)
    if fact.daily_burn_rate > 0 and sigma > 0:
        fact.safety_stock = max(
            1, round(SERVICE_Z * sigma * math.sqrt(max(1, fact.lead_time_days)))
        )
    else:
        fact.safety_stock = 0

    fact.reorder_point = max(
        fact.min_threshold,
        round(fact.daily_burn_rate * fact.lead_time_days) + fact.safety_stock,
    )
    fact.needs_reorder = fact.available_qty <= fact.reorder_point

    if fact.needs_reorder:
        # Cover lead time plus a review cycle, then top up to that target.
        review_days = max(fact.lead_time_days, 14)
        target = round(fact.daily_burn_rate * (fact.lead_time_days + review_days)) + fact.safety_stock
        target = max(target, fact.min_threshold * 2)
        fact.suggested_reorder_qty = max(1, target - fact.available_qty)

    return fact


# ---------------------------------------------------------------------------
# Firestore loading
# ---------------------------------------------------------------------------

def _firestore_client():
    try:
        from inventory_db import db_firestore  # shared, already-initialised app
        return db_firestore
    except Exception:
        return None


def _load_products(client, company_id: str) -> List[Dict[str, Any]]:
    docs = (
        client.collection("companies")
        .document(company_id)
        .collection("products")
        .limit(MAX_PRODUCTS)
        .stream()
    )
    out = []
    for doc in docs:
        data = doc.to_dict() or {}
        data["id"] = doc.id
        out.append(data)
    return out


def _load_transactions(
    client, company_id: str, since: datetime
) -> Dict[str, List[Tuple[datetime, str, int]]]:
    collection = (
        client.collection("companies").document(company_id).collection("transactions")
    )
    try:
        # Positional `where` is deprecated in google-cloud-firestore.
        from google.cloud.firestore_v1.base_query import FieldFilter

        query = collection.where(filter=FieldFilter("date", ">=", since))
    except Exception:
        query = collection.where("date", ">=", since)
    query = query.order_by("date", direction="DESCENDING").limit(MAX_TRANSACTIONS)
    grouped: Dict[str, List[Tuple[datetime, str, int]]] = {}
    for doc in query.stream():
        data = doc.to_dict() or {}
        pid = _text(data.get("productId"))
        if not pid:
            continue
        when = _to_dt(data.get("date"))
        if when is None:
            continue
        qty = abs(_int(data.get("quantity")))
        if qty == 0:
            continue
        grouped.setdefault(pid, []).append((when, _text(data.get("type")), qty))
    return grouped


def _load_customers(client, company_id: str) -> List[Dict[str, Any]]:
    docs = (
        client.collection("companies")
        .document(company_id)
        .collection("customers")
        .limit(MAX_CUSTOMERS)
        .stream()
    )
    out = []
    for doc in docs:
        data = doc.to_dict() or {}
        data["id"] = doc.id
        out.append(data)
    return out


def _group_transactions(
    rows: List[Dict[str, Any]], since: datetime
) -> Dict[str, List[Tuple[datetime, str, int]]]:
    grouped: Dict[str, List[Tuple[datetime, str, int]]] = {}
    for data in rows:
        pid = _text(data.get("productId") or data.get("product_id"))
        if not pid:
            continue
        when = _to_dt(data.get("date"))
        if when is None or when < since:
            continue
        qty = abs(_int(data.get("quantity")))
        if qty == 0:
            continue
        grouped.setdefault(pid, []).append((when, _text(data.get("type")), qty))
    return grouped


def _load_sales_invoices(client, company_id: str) -> List[Dict[str, Any]]:
    docs = (
        client.collection("companies")
        .document(company_id)
        .collection("invoices")
        .limit(MAX_INVOICES)
        .stream()
    )
    out = []
    for doc in docs:
        data = doc.to_dict() or {}
        data["id"] = doc.id
        out.append(data)
    return out


def _load_categories(client, company_id: str) -> List[Dict[str, str]]:
    docs = (
        client.collection("companies")
        .document(company_id)
        .collection("categories")
        .limit(200)
        .stream()
    )
    out = []
    for doc in docs:
        data = doc.to_dict() or {}
        name = _text(data.get("name"))
        if name:
            out.append({"id": doc.id, "name": name})
    return sorted(out, key=lambda c: c["name"].lower())


def _load_locations(client, company_id: str) -> List[str]:
    """The locations the company has configured in settings."""
    try:
        snap = client.collection("companies").document(company_id).get()
        if not snap.exists:
            return []
        data = snap.to_dict() or {}
        raw = data.get("settings.locations")
        if raw is None:
            raw = (data.get("settings") or {}).get("locations")
        return [str(v).strip() for v in (raw or []) if str(v).strip()]
    except Exception:
        return []


def _load_vendors(client, company_id: str) -> Dict[str, Dict[str, Any]]:
    docs = (
        client.collection("companies")
        .document(company_id)
        .collection("vendors")
        .limit(500)
        .stream()
    )
    return {doc.id: (doc.to_dict() or {}) for doc in docs}


def _load_currency(client, company_id: str) -> str:
    """The symbol from Settings > Billing, with the app's own fallback."""
    doc = client.collection("companies").document(company_id).get()
    settings = (doc.to_dict() or {}).get("settings") or {}
    billing = settings.get("billing") if isinstance(settings, dict) else None
    return _text((billing or {}).get("currencySymbol"), money.DEFAULT_SYMBOL)


def _load_batches(client, company_id: str) -> List[Dict[str, Any]]:
    docs = (
        client.collection("companies")
        .document(company_id)
        .collection("batches")
        .limit(MAX_BATCHES)
        .stream()
    )
    out = []
    for doc in docs:
        data = doc.to_dict() or {}
        data["id"] = doc.id
        out.append(data)
    return out


# ---------------------------------------------------------------------------
# Store
# ---------------------------------------------------------------------------

class FactStore:
    """TTL-cached, version-stamped inventory snapshots, one per company."""

    def __init__(self, ttl_seconds: float = TTL_SECONDS, window_days: int = WINDOW_DAYS):
        self.ttl = ttl_seconds
        self.window_days = window_days
        self._lock = threading.RLock()
        self._cache: Dict[str, InventoryFacts] = {}
        self._versions: Dict[str, int] = {}
        # One load per company at a time, and when the last one began.
        self._gates: Dict[str, threading.Lock] = {}
        self._began: Dict[str, float] = {}
        self._loads = 0
        self._serves = 0

    # -- versioning --------------------------------------------------------

    def version(self, company_id: str) -> int:
        return self._versions.get(self._cid(company_id), 0)

    def bump(self, company_id: str) -> int:
        """Invalidate a company's snapshot after a write."""
        cid = self._cid(company_id)
        with self._lock:
            self._versions[cid] = self._versions.get(cid, 0) + 1
            self._cache.pop(cid, None)
            return self._versions[cid]

    @staticmethod
    def _cid(company_id: Optional[str]) -> str:
        return (company_id or "default").strip() or "default"

    # -- access ------------------------------------------------------------

    def get(self, company_id: Optional[str] = "default", force: bool = False) -> InventoryFacts:
        """The company's snapshot, loading it when there is no fresh one.

        A load holds a whole shop in memory, so people who arrive together
        share one instead of each starting their own. With `force`, only a load
        that began after this call will do: an earlier one may predate the
        write the caller wants to see.
        """
        cid = self._cid(company_id)
        asked = time.monotonic()
        with self._lock:
            cached = None if force else self._fresh(cid)
            if cached:
                self._serves += 1
                return cached
            gate = self._gates.setdefault(cid, threading.Lock())

        with gate:
            with self._lock:
                cached = self._fresh(cid)
                if cached and (not force or self._began.get(cid, 0.0) >= asked):
                    self._serves += 1
                    return cached
                began = time.monotonic()
            facts = self._build(cid)
            with self._lock:
                self._loads += 1
                self._drop_expired()
                # A write during the load makes this snapshot out of date. The
                # caller still gets an answer, but nobody after them reuses it.
                if self._versions.get(cid, 0) == facts.version:
                    self._cache[cid] = facts
                    self._began[cid] = began
            return facts

    def _fresh(self, cid: str) -> Optional[InventoryFacts]:
        cached = self._cache.get(cid)
        if cached and (time.time() - cached.generated_at) < self.ttl:
            return cached
        return None

    def _drop_expired(self) -> None:
        """Let go of snapshots too old to serve, so memory follows the shops in
        use now rather than every shop seen since the server started."""
        for cid in [c for c in self._cache if self._fresh(c) is None]:
            del self._cache[cid]

    def stats(self) -> Dict[str, Any]:
        return {
            "companies_cached": len(self._cache),
            "loads": self._loads,
            "cache_serves": self._serves,
            "ttl_seconds": self.ttl,
            "window_days": self.window_days,
        }

    # -- building ----------------------------------------------------------

    def _build(self, company_id: str) -> InventoryFacts:
        now = _now()
        version = self._versions.get(company_id, 0)
        client = _firestore_client()
        warnings: List[str] = []
        source = "firestore"

        raw_products: List[Dict[str, Any]] = []
        tx: Dict[str, List[Tuple[datetime, str, int]]] = {}
        vendors: Dict[str, Dict[str, Any]] = {}
        categories: List[Dict[str, str]] = []
        configured_locations: List[str] = []
        raw_batches: List[Dict[str, Any]] = []
        invoices: List[Dict[str, Any]] = []
        customers_raw: List[Dict[str, Any]] = []
        receivables_loaded = False
        currency = ""

        offline = os.environ.get("OFFLINE_MODE") == "1"

        if client is not None and not offline:
            since = now - timedelta(days=self.window_days)
            with ThreadPoolExecutor(max_workers=9) as pool:
                f_currency = pool.submit(_load_currency, client, company_id)
                f_products = pool.submit(_load_products, client, company_id)
                f_tx = pool.submit(_load_transactions, client, company_id, since)
                f_vendors = pool.submit(_load_vendors, client, company_id)
                f_cats = pool.submit(_load_categories, client, company_id)
                f_locs = pool.submit(_load_locations, client, company_id)
                f_batches = pool.submit(_load_batches, client, company_id)
                f_invoices = pool.submit(_load_sales_invoices, client, company_id)
                f_customers = pool.submit(_load_customers, client, company_id)
                try:
                    raw_products = f_products.result()
                except Exception as exc:
                    warnings.append(f"product load failed: {exc}")
                try:
                    tx = f_tx.result()
                except Exception as exc:
                    warnings.append(f"transaction load failed: {exc}")
                try:
                    vendors = f_vendors.result()
                except Exception as exc:
                    warnings.append(f"vendor load failed: {exc}")
                try:
                    categories = f_cats.result()
                except Exception as exc:
                    warnings.append(f"category load failed: {exc}")
                try:
                    configured_locations = f_locs.result()
                except Exception as exc:
                    warnings.append(f"location load failed: {exc}")
                try:
                    currency = f_currency.result()
                except Exception as exc:
                    warnings.append(f"currency load failed: {exc}")
                try:
                    raw_batches = f_batches.result()
                except Exception as exc:
                    warnings.append(f"batch load failed: {exc}")
                try:
                    invoices = f_invoices.result()
                    receivables_loaded = True
                except Exception as exc:
                    warnings.append(f"invoice load failed: {exc}")
                try:
                    customers_raw = f_customers.result()
                except Exception as exc:
                    warnings.append(f"customer load failed: {exc}")

        # The local JSON store is a development convenience only. Silently
        # falling back to it in production is what let one tenant be shown
        # another's data, so it is now reachable exclusively via OFFLINE_MODE.
        # A company with no products in Firestore legitimately has an empty
        # catalog, and the assistant should say so rather than invent one.
        if offline or client is None:
            raw_products = self._local_products(company_id)
            raw_batches = self._local_batches(company_id)
            invoices = self._local_invoices(company_id)
            customers_raw = self._local_customers(company_id)
            tx = _group_transactions(
                self._local_transactions(company_id),
                now - timedelta(days=self.window_days),
            )
            receivables_loaded = True
            source = "local" if raw_products else "empty"
            if client is None and not offline:
                warnings.append(
                    "No Firestore client available; serving the local snapshot. "
                    "Set OFFLINE_MODE=1 to make this explicit."
                )
        elif not raw_products:
            source = "empty"

        products = [
            derive_product_fact(raw, tx, vendors, self.window_days, now)
            for raw in raw_products
        ]
        batches = [derive_batch_fact(raw) for raw in raw_batches]
        customer_names = {
            _text(c.get("id")): _text(c.get("name"))
            for c in customers_raw
            if _text(c.get("id"))
        }
        invoice_facts = [derive_invoice_fact(raw, customer_names) for raw in invoices]
        customers = [
            {"id": _text(c.get("id")), "name": _text(c.get("name"))}
            for c in customers_raw
            if _text(c.get("id")) or _text(c.get("name"))
        ]

        facts = InventoryFacts(
            company_id=company_id,
            version=version,
            generated_at=time.time(),
            window_days=self.window_days,
            products=products,
            batches=batches,
            invoices=invoice_facts,
            customers=customers,
            source=source,
            warnings=warnings,
            categories=categories,
            configured_locations=configured_locations,
            supplier_names=[str(v.get("name") or "").strip() for v in vendors.values()],
            sales_margin=realized_margin_from_invoices(invoices),
            currency=currency,
            receivables_loaded=receivables_loaded,
        )
        for warning in warnings:
            print(f"[FactStore:{company_id}] {warning}")
        return facts.index()

    @staticmethod
    def _local_products(company_id: str) -> List[Dict[str, Any]]:
        """Offline/dev fallback: adapt the local JSON store to the Firestore shape."""
        try:
            from inventory_db import db_instance
        except Exception:
            return []
        adapted = []
        for p in db_instance.get_all_products(company_id=company_id):
            adapted.append(
                {
                    "id": _text(p.get("id")) or _text(p.get("barcode")),
                    "barcode": _text(p.get("barcode")),
                    "name": p.get("name"),
                    "quantity": p.get("stock", 0),
                    "heldQuantity": p.get("held_quantity", 0),
                    "lowStockThreshold": p.get("min_threshold", 10),
                    "categoryName": p.get("category", "General"),
                    "costPrice": p.get("cost_price", 0.0),
                    "sellingPrice": p.get("selling_price", 0.0),
                    "locationQuantities": p.get("location_quantities") or (
                        {p["location"]: p.get("stock", 0)} if p.get("location") else {}
                    ),
                    "preferredVendorId": p.get("vendor_id", ""),
                    "preferredVendorName": p.get("vendor_name", ""),
                    "unit": p.get("unit", "pcs"),
                    "packUnit": p.get("pack_unit", ""),
                    "unitsPerPack": p.get("units_per_pack", 1),
                }
            )
        return adapted

    @staticmethod
    def _local_batches(company_id: str) -> List[Dict[str, Any]]:
        try:
            from inventory_db import db_instance
        except Exception:
            return []
        getter = getattr(db_instance, "get_batches", None)
        if not callable(getter):
            return []
        return list(getter(company_id=company_id) or [])

    @staticmethod
    def _local_invoices(company_id: str) -> List[Dict[str, Any]]:
        try:
            from inventory_db import db_instance
        except Exception:
            return []
        getter = getattr(db_instance, "get_invoices", None)
        if not callable(getter):
            return []
        return list(getter(company_id=company_id) or [])

    @staticmethod
    def _local_customers(company_id: str) -> List[Dict[str, Any]]:
        try:
            from inventory_db import db_instance
        except Exception:
            return []
        getter = getattr(db_instance, "get_customers", None)
        if not callable(getter):
            return []
        return list(getter(company_id=company_id) or [])

    @staticmethod
    def _local_transactions(company_id: str) -> List[Dict[str, Any]]:
        try:
            from inventory_db import db_instance
        except Exception:
            return []
        getter = getattr(db_instance, "get_transactions", None)
        if not callable(getter):
            return []
        return list(getter(company_id=company_id) or [])


fact_store = FactStore()
