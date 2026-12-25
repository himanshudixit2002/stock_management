"""A supplier's bill: read and matched (`scan_bill`), then added (`commit_bill`).

Scanning never writes. Only `commit_bill` touches stock, and only with what the
shopkeeper has seen and confirmed.

A bill counts in boxes, a shop in pieces. "2 BOX" at 182.40 is 48 pieces at 7.60,
and it is the 48 and the 7.60 that go into the books, so every row is worked out
in the unit its product is kept in, with the free ones in it and the discount off.
"""

from __future__ import annotations

import math
import re
import threading
import uuid
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, NamedTuple, Optional, Sequence, Tuple

import bill_match
import bill_reader
import db
import plan_limits
import units
import writes
from bill_sums import Bill, Row, say
from bill_units import FIXED, LOOSE, PACKS, SINGLES, measured, name_of, unit_of
from facts import ProductFact, fact_store
from place_names import PlaceNames

MAX_BILL_LINES = 500
MAX_BILL_QTY = 1_000_000
_IST = timezone(timedelta(hours=5, minutes=30))
_IDEMPOTENCY_KEY_RE = re.compile(r"^[A-Za-z0-9_-]{8,128}$")
_offline_commits_lock = threading.Lock()
_offline_commits: Dict[Tuple[str, str], Dict[str, Any]] = {}


def _strict_qty_int(qty: Any) -> Optional[int]:
    if qty is None or isinstance(qty, bool):
        return None
    try:
        f = float(qty)
    except (TypeError, ValueError, OverflowError):
        return None
    if not math.isfinite(f) or f <= 0 or f > MAX_BILL_QTY:
        return None
    if abs(f - round(f)) > 1e-9:
        return None
    return int(round(f))


def _strict_nonneg_float(value: Any) -> Optional[float]:
    if value is None:
        return 0.0
    if isinstance(value, bool):
        return None
    try:
        n = float(value)
    except (TypeError, ValueError, OverflowError):
        return None
    if not math.isfinite(n) or n < 0:
        return None
    return n


# ---------------------------------------------------------------------------
# How many pieces came in, and what one of them cost
# ---------------------------------------------------------------------------


class Into(NamedTuple):
    """What a row adds to a product, in the unit that product is kept in."""

    qty: float
    price: float
    qty_sure: bool
    price_sure: bool
    note: str = ""


def _boxes(row: Row, per: float) -> List[float]:
    """ "2 box, 1 free" at 24 in a box is 72. Or 49: some suppliers count the free ones in pieces."""
    paid_for, free = (row.qty or 0) * per, row.free
    return [paid_for + free * per, paid_for + free] if free else [paid_for]


def _counts(row: Row, product: ProductFact) -> List[Tuple[float, bool]]:
    """How many of [product] the row can be, the likeliest first, and whether that is told and not guessed."""
    base, said = unit_of(product.unit), unit_of(row.unit)
    many = (row.qty or 0) + row.free
    held = product.units_per_pack if product.has_pack else 0
    packs = [n for n in row.packs if n > 1]
    if row.pieces is not None:
        # Its price is for one piece, so the free ones are pieces too.
        return [(row.pieces + row.free, not row.pieces_guessed or row.pieces == (row.qty or 0) * held)]
    if base in LOOSE:
        # The shop counts tablets, the bill mostly strips of fifteen.
        strips = [(many * n, said != base) for n in packs or [held] if n]
        return [(many, True), *strips] if said == base or not strips else [*strips, (many, False)]
    if said and said == base:
        return [(many, True)]
    if measured(said, base):
        return [(many * (measured(said, base) or 0), True)]
    if said in FIXED and base in SINGLES:
        return [(many * FIXED[said], True)]

    # "2 bag" of something kept in kg: the bag says "50 kg".
    weights = [value * (measured(kind, base) or 0) for kind, value in name_of(f"{row.name} {row.pack}").sizes if measured(kind, base)]
    if said in PACKS or (held and said == unit_of(product.pack_unit)):
        told = packs or weights
        if held and (held in told or not told and units.same_pack(row.unit, product.pack_unit)):
            sure, sizes = True, [held]
        else:
            sure, sizes = len(told) == 1 and not held, [*told, *([held] if held else [])]
        ways = [n for per in sizes for n in _boxes(row, per)] or [many]
        return [(n, sure and at == 0) for at, n in enumerate(ways)]
    if base in PACKS:
        # The bill counts pieces, the shop full boxes. Or it has no column for that at all.
        return [(many, False), *((many / n, False) for n in [*packs, held] if n)]
    # "10 kg" of something in packets of 500 g: twenty of them.
    size = f"{product.name} {getattr(product, 'size', '')}"
    by_size = [many * (measured(said, kind) or 0) / value for kind, value in name_of(size).sizes if measured(said, kind)]
    # "1x24" beside a 2, and no word of boxes: two of them, or forty-eight.
    return [*((n, True) for n in by_size), (many, bool(said) or not packs), *((many * n, False) for n in [held, *packs, *weights] if n)]


def _believable(price: float, row: Row, product: ProductFact) -> Optional[bool]:
    """Whether [price] can be that of one: going by what the shop paid last, or else by the MRP. None without either."""
    if product.cost_price > 0:
        return 0.75 <= price / product.cost_price <= 1.35
    mrp = row.mrp or float(getattr(product, "mrp", 0) or 0) or product.selling_price
    return 0.25 <= price / mrp <= 1.08 if mrp > 0 else None


def _by_last_price(row: Row, product: ProductFact, paid: float) -> float:
    """How many are in "1 box" when nobody says it: 924 for things that cost 15.40 is 60 of them. 0 if it is not clear."""
    boxes = (row.qty or 0) + row.free
    if not boxes or product.cost_price <= 0 or unit_of(row.unit) not in PACKS or row.packs or product.has_pack:
        return 0
    each = paid / boxes / product.cost_price
    return boxes * round(each) if each >= 1.9 and abs(each / round(each) - 1) <= 0.04 else 0


def _which(row: Row, product: ProductFact, paid: float) -> Tuple[float, bool, str]:
    """The count, whether it is sure, and what to say about it."""
    options = _counts(row, product)
    count, told = options[0]
    fits = _believable(paid / count, row, product)
    if fits is False:
        other = next((n for n, _ in options[1:] if _believable(paid / n, row, product)), 0) or _by_last_price(row, product, paid)
        if other:
            return other, False, f"Going by the price, this is {say(other)} {product.unit}. Please check."
    # "10 bag" of flour, at the price of one. What was paid last time tells a strip from a box.
    if told or fits and (len(options) == 1 or not row.unit and product.cost_price > 0):
        return count, True, ""
    if product.has_pack and row.packs:
        return count, False, f"Your shop has {product.units_per_pack} in 1 {product.pack_unit}, the bill says {row.packs[0]}. Please check."
    return count, False, f"How many {product.unit} are in 1 {row.unit.lower() or 'pack'}? The bill does not say."


def _paid(row: Row, gst_in_cost: bool, rate: Optional[float]) -> Tuple[Optional[float], bool]:
    """What the row cost, written the way this shop writes its buying prices, and whether that could be told."""
    wanted, other = (row.with_gst, row.without_gst) if gst_in_cost else (row.without_gst, row.with_gst)
    if wanted is not None or other is None:
        return wanted, True
    if rate is None:
        return other, False
    return other * (1 + rate / 100) if gst_in_cost else other / (1 + rate / 100), True


_NO_COUNT = "How many came is not clear on the bill."
_GST_INSIDE = "GST is inside this price. The bill does not say how much."
_GST_ON_TOP = "GST comes on top of this price. The bill does not say how much."


def _price(paid: float, count: float) -> float:
    # A shampoo sachet costs 0.735; for the rest two places are enough.
    return round(paid / count, 2 if paid >= count else 4)


def into(row: Row, product: ProductFact, gst_in_cost: bool) -> Into:
    """[row] as stock of [product]."""
    count, told = _counts(row, product)[0]
    if row.is_free:
        return _whole(Into(count, 0.0, told and row.qty_sure, True, "Free goods."), product)
    paid, gst_known = _paid(row, gst_in_cost, getattr(product, "tax_rate", None))
    if not count or paid is None:
        return Into(count, 0.0, False, False, row.note or _NO_COUNT)

    count, sure, note = _which(row, product, paid)
    price = _price(paid, count)
    qty_sure, price_sure = sure and row.qty_sure, sure and row.rate_sure
    if row.made == "rate" and product.cost_price > 0 and abs(price / product.cost_price - 1) <= 0.15:
        # The bill prints no price for one. This is what the shop always pays, so the count is right too.
        qty_sure = price_sure = sure
    if not note and _believable(price, row, product) is False:
        qty_sure = price_sure = False             # it is the count that is wrong more often than the price
        note = f"You paid {say(product.cost_price)} last time. Please check." if product.cost_price > 0 else "This does not fit the MRP. Please check."
    if not gst_known:
        price_sure, note = False, note or (_GST_ON_TOP if gst_in_cost else _GST_INSIDE)
    return _whole(Into(count, price, qty_sure, price_sure, row.note or note), product)


def _whole(found: Into, product: ProductFact) -> Into:
    """Stock is counted in whole units, so two and a half is a question."""
    if abs(found.qty - round(found.qty)) < 1e-6:
        return found._replace(qty=float(round(found.qty)))
    return found._replace(qty=round(found.qty, 3), qty_sure=False, note=f"Stock is counted in whole {product.unit}. Please write a whole number.")


def as_new(row: Row, gst_in_cost: bool) -> Tuple[Into, str]:
    """[row] as a product the shop does not have yet, and the unit to count it in."""
    said, packs = unit_of(row.unit), [n for n in row.packs if n > 1]
    unit, count, sure, note = said or "pcs", (row.qty or 0) + row.free, True, ""
    if row.pieces is not None:
        unit, count, sure = "pcs" if said in PACKS or not said else said, row.pieces + row.free, not row.pieces_guessed
    elif said in FIXED:
        unit, count = "pcs", count * FIXED[said]
    elif said in PACKS and packs:
        unit, count, sure = "pcs", count * packs[0], len(packs) == 1
    elif said in PACKS:
        sure, note = False, f"How many are in 1 {row.unit.lower()}? The bill does not say."
    paid, told = _paid(row, gst_in_cost, None)
    if row.is_free:
        return Into(count, 0.0, sure and row.qty_sure, True, "Free goods."), unit
    if not count or paid is None:
        return Into(count, 0.0, False, False, row.note or _NO_COUNT), unit
    price = _price(paid, count)
    if not said and packs and row.pieces is None and not (row.mrp and 0.25 <= price / row.mrp <= 1.08):
        # "1x24" beside a 2, and no word of boxes. Only the MRP could tell two from forty-eight.
        sure, note = False, note or f"Is this {say(count)}, or {say(count * packs[0])}? The bill does not say."
    if not note and row.mrp and price > row.mrp * 1.08:
        sure, note = False, f"This is more than the MRP of {say(row.mrp)}. Please check."
    return Into(count, price, sure and row.qty_sure, sure and row.rate_sure and told, row.note or note or ("" if told else _GST_ON_TOP if gst_in_cost else _GST_INSIDE)), unit


# ---------------------------------------------------------------------------
# Scanning
# ---------------------------------------------------------------------------


def _candidate(product: ProductFact, score: float, found: Into) -> Dict[str, Any]:
    return {
        "product_id": product.id,
        "barcode": product.barcode,
        "name": product.name,
        "current_stock": int(product.quantity),
        "unit": product.unit or "pcs",
        "cost_price": float(product.cost_price or 0.0),
        "score": round(score, 4),
        "location": product.location or "",
        # The row as stock of this product: another one may come in other boxes.
        "qty": found.qty,
        "buy_rate": found.price,
        "note": found.note,
    }


def _line(index: int, row: Row, choice: bill_match.Choice, gst_in_cost: bool) -> Dict[str, Any]:
    candidates = [(p, into(row, p, gst_in_cost)) for p in choice.products]
    new, new_unit = as_new(row, gst_in_cost)
    found, unit = (candidates[0][1], candidates[0][0].unit or "pcs") if candidates else (new, new_unit)
    line: Dict[str, Any] = {
        "line_id": f"line-{index + 1}",
        "raw_name": row.name,
        "qty": found.qty,
        "unit": unit,
        "buy_rate": found.price,
        # Older apps read these three; what they show in amber are the two after.
        "confidence": 1.0 if found.qty_sure and found.price_sure else 0.5,
        "qty_confidence": 1.0 if found.qty_sure else 0.5,
        "rate_confidence": 1.0 if found.price_sure else 0.5,
        # The sums on the bill could not confirm this number.
        "low_confidence_qty": not found.qty_sure,
        "low_confidence_rate": not found.price_sure,
        "status": choice.status,
        "matched_product": None,
        "candidates": [_candidate(p, 1.0 - 0.1 * at, f) for at, (p, f) in enumerate(candidates)],
        "new_item": None if choice.status == "matched" else {"name": row.name, "qty": new.qty, "unit": new_unit, "buy_rate": new.price},
        "before_stock": None,
        "after_stock": None,
        "checked": True,
        # As printed.
        "said_qty": row.qty or row.loose,
        "said_unit": row.unit or None,
        "loose_qty": row.loose if row.qty else None,
        "free_qty": row.free or None,
        "pack": row.pack or None,
        "mrp": row.mrp,
        "rate": row.rate,
        "gst_percent": row.gst,
        "amount": row.amount,
        "batch": row.batch or None,
        "expiry": row.expiry or None,
        "note": found.note,
    }
    if choice.status == "matched":
        before = int(choice.products[0].quantity)
        line.update(matched_product=line["candidates"][0], before_stock=before, after_stock=before + round(found.qty))
    return line


def _billing(company_id: str) -> Dict[str, Any]:
    """Settings > Bills and GST, as the app keeps them. Empty when they cannot be read."""
    client = _firestore_client()
    if client is None:
        return {}
    try:
        settings = (client.collection("companies").document(company_id).get().to_dict() or {}).get("settings") or {}
        return (settings.get("billing") if isinstance(settings, dict) else None) or {}
    except Exception as exc:
        print(f"[bills] billing settings could not be read: {type(exc).__name__}")
        return {}


def _gst_in_cost(billing: Dict[str, Any]) -> bool:
    """Whether this shop writes down its buying prices with GST in them.

    When nobody has said, they are without it, as in the app's reports; but a shop
    that charges no GST gets none back, so to it the GST is part of the price.
    """
    said = billing.get("costIncludesTax")
    return said if isinstance(said, bool) else billing.get("enableTax") is False


def _plain_number(number: str) -> str:
    return re.sub(r"[^a-z0-9]", "", number.lower()).lstrip("0")


def _added_before(company_id: str, supplier: str, number: str) -> str:
    """The day this supplier's bill was added already, as 2026-12-18, or empty."""
    if not _plain_number(number):
        return ""
    try:
        client = _firestore_client()
        if client is None:
            with _offline_commits_lock:
                found = [c for (cid, _), c in _offline_commits.items() if cid == company_id]
        else:
            spellings = list(dict.fromkeys([number, number.upper(), number.lower(), number.replace(" ", "")]))
            asked = client.collection("companies").document(company_id).collection("bill_commits")
            from google.cloud.firestore_v1.base_query import FieldFilter

            found = [d.to_dict() or {} for d in asked.where(filter=FieldFilter("bill_number", "in", spellings)).limit(20).stream()]
    except Exception as exc:
        print(f"[bills] earlier bills could not be read: {type(exc).__name__}")
        return ""
    who, days = bill_match.supplier_key(supplier), []
    for commit in found:
        if commit.get("status") != "completed" or _plain_number(str(commit.get("bill_number") or "")) != _plain_number(number):
            continue
        names = [bill_match.supplier_key(str(commit.get(key) or "")) for key in ("supplier_name", "printed_supplier")]
        when = commit.get("created_at")
        if isinstance(when, datetime) and (not who or not any(names) or any(bill_match.same_supplier(who, name) for name in names)):
            days.append(when.astimezone(_IST).date().isoformat())
    return max(days, default="")


def _fold_free(rows: List[Row]) -> List[Row]:
    """Free goods on a row of their own, put with the same goods that were paid for: two prices for one thing is none."""
    paid = {(name_of(r.name)[:2], unit_of(r.unit)): r for r in reversed(rows) if not r.is_free}
    kept = []
    for row in rows:
        same = paid.get((name_of(row.name)[:2], unit_of(row.unit))) if row.is_free and row.qty else None
        if same is None:
            kept.append(row)
        else:
            same.free += (row.qty or 0) + row.free
    return kept


def _checked(bill: Bill) -> str:
    """Whether the bill adds up, in words."""
    if bill.unclear:
        return "This photo is hard to read, so no number here is sure. A new one, closer and in good light, is better."
    if bill.adds_up is None:
        return "There is no total on this bill to check with. Please look at every row."
    if bill.adds_up:
        return "The rows add up to the total of the bill."
    return f"The rows come to {say(bill.rows_total)}, but by the total they should come to {say(bill.should_be)}. A row may be missing or wrong."


def _readable(facts: Any) -> Any:
    """[facts], unless the products could not be read: every row would then be a new product."""
    if not facts.products_loaded:
        raise bill_reader.BillError("shop_unreadable", "I can't open your products right now. Please try again in a moment.", 503)
    return facts


def scan_bill(company_id: str, pages: Sequence[bill_reader.Page]) -> Dict[str, Any]:
    """Reads the bill on [pages] and matches its rows with this shop. Writes nothing."""
    # The shop is read while Google reads the bill, so it costs no time.
    with ThreadPoolExecutor(max_workers=3) as pool:
        facts_soon = pool.submit(fact_store.get, company_id, True)
        billing_soon = pool.submit(_billing, company_id)
        names_soon = pool.submit(bill_match.remembered, _firestore_client(), company_id)
        bill = bill_reader.read(pages)
        facts, billing, names = _readable(facts_soon.result()), billing_soon.result(), names_soon.result()
    bill.rows = _fold_free(bill.rows)
    choices = bill_match.match(bill.rows, facts.products, bill.supplier, names)
    gst_in_cost = _gst_in_cost(billing)
    # On a crooked photo the buyer's GST number is easily taken for the supplier's.
    own = str(billing.get("taxId") or "").strip().upper()
    return {
        "supplier_name": bill.supplier,
        "bill_number": bill.number,
        "bill_date": bill.date,
        "total_amount": bill.total or 0.0,
        "line_count": len(bill.rows),
        "lines": [_line(i, row, choice, gst_in_cost) for i, (row, choice) in enumerate(zip(bill.rows, choices))],
        "mime_type": pages[0].mime,
        "wrote": False,
        "pages": len(pages),
        "supplier_gstin": "" if bill.gstin == own else bill.gstin,
        "supplier_phone": bill.phone,
        "gst_total": bill.gst,
        "adds_up": bill.adds_up,
        "check_note": _checked(bill),
        "gst_in_price": gst_in_cost if bill.gst or bill.inclusive or any(r.gst for r in bill.rows) else None,
        "already_added": _added_before(company_id, bill.supplier, bill.number) or None,
    }


def _default_location(facts: Any, product: Optional[ProductFact] = None) -> str:
    """Where goods go when nobody has said where. Never nowhere: the app adds up the places."""
    if product and product.location:
        return product.location
    return next(iter([*facts.configured_locations, *facts.known_locations]), writes.USUAL_PLACE)


def _firestore_client():
    return db.client()


# A bill that is being added for longer than this is not: the machine went away meanwhile.
_ADDING_SECONDS = 120


def _commit_ref(client, company_id: str, key: str):
    return client.collection("companies").document(company_id).collection("bill_commits").document(key)


def _claim(client, company_id: str, key: str, claim: Dict[str, Any]) -> Tuple[str, Dict[str, Any]]:
    """("claimed", {}) when this bill can be added now, else what became of it: completed or in_progress."""
    def answer(existing: Dict[str, Any]) -> Optional[Tuple[str, Dict[str, Any]]]:
        if existing.get("status") == "completed":
            return "completed", existing
        since = existing.get("created_at")
        fresh = isinstance(since, datetime) and (datetime.now(timezone.utc) - since).total_seconds() < _ADDING_SECONDS
        return ("in_progress", existing) if existing.get("status") == "in_progress" and fresh else None

    if client is None:
        with _offline_commits_lock:
            found = answer(_offline_commits.get((company_id, key)) or {})
            if found is None:
                _offline_commits[(company_id, key)] = claim
            return found or ("claimed", {})

    from firebase_admin import firestore

    ref = _commit_ref(client, company_id, key)

    @firestore.transactional
    def _txn(transaction):
        snap = ref.get(transaction=transaction)
        found = answer((snap.to_dict() or {}) if snap.exists else {})
        if found is None:
            transaction.set(ref, claim)
        return found or ("claimed", {})

    return _txn(client.transaction())


def _let_go(client, company_id: str, key: str) -> None:
    """Nothing was added: the same bill can be tried again at once."""
    if client is None:
        with _offline_commits_lock:
            _offline_commits.pop((company_id, key), None)
        return
    try:
        _commit_ref(client, company_id, key).delete()
    except Exception as exc:
        print(f"[bills] claim stays for a while: {type(exc).__name__}")


def _refused(message: str, error: str = "write_failed", **more: Any) -> Dict[str, Any]:
    return {"success": False, "error": error, "message": message, **more}


def _add_all(
    client, company_id: str, key: str, planned: List[Dict[str, Any]], reason: str, supplier: str, bill_number: str, *, can_edit_products: bool,
) -> Dict[str, Any]:
    """Everything on the bill in one step, new products too: all of it goes in, or nothing."""
    from firebase_admin import firestore

    company_ref = client.collection("companies").document(company_id)
    new_refs = {at: company_ref.collection("products").document() for at, step in enumerate(planned) if step["kind"] == "create"}

    @firestore.transactional
    def _txn(transaction):
        # Firestore wants everything read before anything is written.
        company_snap = company_ref.get(transaction=transaction)
        company = (company_snap.to_dict() or {}) if company_snap is not None and getattr(company_snap, "exists", False) else {}
        if company and not writes._is_active_company(company):
            return _refused("This workspace is not active.", "company_inactive", status_code=403)
        live: Dict[str, Dict[str, Any]] = {}
        for step in planned:
            if step["kind"] == "stock_in" and step["product"].id not in live:
                snap = company_ref.collection("products").document(step["product"].id).get(transaction=transaction)
                if not snap.exists:
                    return _refused(f"{step['product'].name} no longer exists.", "unknown_product")
                live[step["product"].id] = snap.to_dict() or {}
        counter: Dict[str, Any] = {}
        if new_refs:
            room, why_not = plan_limits.room_for(client, company_id, company, plan_limits.PRODUCTS, len(new_refs))
            if room is None:
                return _refused(why_not, "plan_limit")
            counter = room

        now = datetime.now(timezone.utc)
        called = PlaceNames(company.get("settings"))
        results: List[Dict[str, Any]] = []
        changed: Dict[str, Dict[str, Any]] = {}
        history: List[Dict[str, Any]] = []
        for at, step in enumerate(planned):
            qty, rate = step["qty"], step["buy_rate"]
            if step["kind"] == "create":
                body = writes.new_product_document(company, now, name=step["name"], quantity=qty, location=step["location"], cost_price=rate, unit=step["unit"], vendor_name=supplier)
                transaction.set(new_refs[at], body)
                history.append(writes.opening_stock(new_refs[at].id, body, now, step["location"], supplier, reason))
                step["product_id"] = new_refs[at].id
                results.append({"kind": "create", "product_name": step["name"], "product_id": new_refs[at].id, "quantity": qty, "buy_rate": rate, "cost_price": rate})
                continue
            product: ProductFact = step["product"]
            data = live[product.id]
            counted_in = str(data.get("baseUnit") or data.get("unit") or "pcs")
            if not units.same_label(counted_in, product.unit):
                return _refused(f"{product.name} is counted in {counted_in} now, not in {product.unit}. Please scan the bill again.", "unit_changed")
            old = int(data.get("quantity", 0) or 0)
            places = called.counts(data.get("locationQuantities"))
            if places and sum(places.values()) != old:
                return _refused(f"{product.name} totals disagree with its locations. Fix that first.")
            place = called.of((step["location"] or "").strip())
            if not places and old > 0:
                place = ""                       # stock without a place: naming one would make the rest disappear
            updated, problem = writes._plan_location_changes(places, {}, qty, place or None)
            if problem:
                return _refused(problem)
            patch = changed.setdefault(product.id, {"updatedAt": now, "updatedBy": writes.AI_ACTOR_ID, "updatedByName": writes.AI_ACTOR_NAME})
            live_cost = data.get("costPrice")
            data["quantity"] = patch["quantity"] = old + qty
            if updated:
                data["locationQuantities"] = patch["locationQuantities"] = updated
            if can_edit_products and rate > 0:
                data["costPrice"] = patch["costPrice"] = rate
            if supplier:
                patch["lastVendorName"] = supplier
            history.append(writes._transaction_payload(
                product, "stock_in", qty, reason, now, location=place or product.location, vendor_name=supplier,
                unit_cost=rate if rate > 0 else None, cost_price=live_cost, cost_price_provided=True,
            ))
            results.append({
                "kind": "stock_in", "product_id": product.id, "product_name": product.name, "barcode": product.barcode, "old_stock": old, "new_stock": old + qty,
                "quantity": qty, "buy_rate": rate, "cost_price": rate if can_edit_products and rate > 0 else writes._valid_cost(live_cost) or 0.0,
            })

        for pid, patch in changed.items():
            transaction.update(company_ref.collection("products").document(pid), patch)
        for body in history:
            transaction.set(company_ref.collection("transactions").document(), body)
        if counter:
            transaction.update(company_ref, counter)
        response = _added(results, supplier, bill_number)
        transaction.set(_commit_ref(client, company_id, key), {"status": "completed", "updated_at": now, "response": response, "results": results, "added": len(results)}, merge=True)
        return response

    return _txn(client.transaction())


def _added(results: List[Dict[str, Any]], supplier: str, bill_number: str) -> Dict[str, Any]:
    return {"success": True, "added": len(results), "supplier_name": supplier, "bill_number": bill_number, "results": results, "message": f"{len(results)} items added to stock"}


def _after_an_error(client, company_id: str, key: str, exc: BaseException) -> Dict[str, Any]:
    """The database gave no answer. It may have added the bill all the same, and says so itself."""
    print(f"[bills] {type(exc).__name__} while a bill was added")
    try:
        found = _commit_ref(client, company_id, key).get()
        kept = (found.to_dict() or {}) if found.exists else {}
    except Exception:
        return _refused("I can't tell whether this bill was added. Look at the stock of one of its items before you try again.", "not_known", status_code=503)
    if kept.get("status") == "completed" and isinstance(kept.get("response"), dict):
        return kept["response"]
    _let_go(client, company_id, key)
    return _refused("Nothing was added. Please try again.", status_code=503)


def _add_offline(company_id: str, planned: List[Dict[str, Any]], reason: str, supplier: str, bill_number: str, can_edit_products: bool) -> Dict[str, Any]:
    """The same in a made-up shop."""
    results: List[Dict[str, Any]] = []
    for step in planned:
        qty, rate = step["qty"], step["buy_rate"]
        if step["kind"] == "create":
            made = writes.create_product(company_id, name=step["name"], quantity=qty, location=step["location"], cost_price=rate, unit=step["unit"], vendor_name=supplier)
            if not made.get("success"):
                return _refused(str(made.get("error")))
            step["product_id"] = made["product_id"]
            results.append({"kind": "create", "product_name": step["name"], "product_id": made["product_id"], "quantity": qty, "buy_rate": rate, "cost_price": rate})
            continue
        product = step["product"]
        done = writes.update_stock(product, qty, reason=reason, company_id=company_id, location=step["location"] or None, unit_cost=rate if rate > 0 else None,
                                   update_product_cost=rate > 0 and can_edit_products, vendor_name=supplier)
        if not done.get("success"):
            return _refused(str(done.get("error")))
        results.append({
            "kind": "stock_in", "product_id": product.id, "product_name": product.name, "barcode": product.barcode, "old_stock": done["old_stock"], "new_stock": done["new_stock"],
            "quantity": qty, "buy_rate": rate, "cost_price": rate if rate > 0 and can_edit_products else product.cost_price,
        })
    return _added(results, supplier, bill_number)


def _keep_names(company_id: str, supplier: str, planned: List[Dict[str, Any]]) -> None:
    """What this supplier calls things, so that the next bill needs no choosing. The shop's own names need no keeping."""
    pairs = []
    for step in planned:
        product = step.get("product")
        name = product.name if product else step.get("name", "")
        if bill_match.key_of(step["printed"]) != bill_match.key_of(name):
            pairs.append((step["printed"], product.id if product else str(step.get("product_id") or "")))
    bill_match.remember(_firestore_client(), company_id, supplier, pairs)


def keep_names(company_id: str, supplier: str, names: Sequence[Tuple[str, str]]) -> int:
    """What was which product on a bill that the app put into the stock itself. Only products of this shop count."""
    ours = {p.id: p.name for p in fact_store.get(company_id).products}
    pairs = [
        (printed, pid) for printed, pid in names
        if pid in ours and bill_match.key_of(printed) != bill_match.key_of(ours[pid])
    ]
    bill_match.remember(_firestore_client(), company_id, supplier, pairs)
    return len(pairs)


def commit_bill(
    company_id: str,
    payload: Dict[str, Any],
    *,
    can_add_products: bool = True,
    can_edit_products: bool = True,
) -> Dict[str, Any]:
    raw_key = payload.get("idempotency_key")
    idempotency_key: Optional[str] = None
    if raw_key is not None and str(raw_key).strip():
        candidate = str(raw_key).strip()
        if not _IDEMPOTENCY_KEY_RE.match(candidate):
            return {
                "success": False,
                "error": "invalid_idempotency_key",
                "message": "Invalid idempotency key format.",
                "status_code": 400,
            }
        idempotency_key = candidate

    facts = _readable(fact_store.get(company_id, force=True))
    supplier = str(payload.get("supplier_name") or "").strip()
    # As it stands on the bill, when the owner wrote another name for it.
    printed_supplier = str(payload.get("printed_supplier") or "").strip()
    bill_number = str(payload.get("bill_number") or "").strip()
    reason_bits = ["Supplier bill"]
    if bill_number:
        reason_bits.append(f"#{bill_number}")
    if supplier:
        reason_bits.append(f"from {supplier}")
    reason = " ".join(reason_bits)

    incoming = payload.get("lines") or []
    if not isinstance(incoming, list) or not incoming:
        return {"success": False, "error": "no_lines", "message": "Nothing to add."}
    if len(incoming) > MAX_BILL_LINES:
        return {
            "success": False,
            "error": "too_many_lines",
            "message": f"Bills can contain at most {MAX_BILL_LINES} lines per commit.",
            "status_code": 400,
        }

    planned: List[Dict[str, Any]] = []
    for raw in incoming:
        if not isinstance(raw, dict):
            continue
        if raw.get("checked") is False:
            continue
        status = str(raw.get("status") or "")
        create_new = bool(raw.get("create_new"))
        label = raw.get("name") or raw.get("raw_name") or "a line"
        qty = _strict_qty_int(raw.get("qty"))
        if qty is None:
            return {
                "success": False,
                "error": "invalid_qty",
                "message": (
                    f"Quantity for {label} must be a whole number between 1 and {MAX_BILL_QTY:,}."
                ),
            }
        buy_rate = _strict_nonneg_float(raw.get("buy_rate"))
        if buy_rate is None:
            return {
                "success": False,
                "error": "invalid_rate",
                "message": f"Buy rate for {label} must be a non-negative number.",
            }
        if status == "ambiguous" and not create_new and not raw.get("product_id"):
            return {
                "success": False,
                "error": "unresolved_ambiguous",
                "message": "Pick an item for every amber row before confirming.",
            }
        if create_new or (status == "unmatched" and not raw.get("product_id")):
            if not can_add_products:
                return {
                    "success": False,
                    "error": "permission_denied",
                    "message": "Your role cannot create new products.",
                }
            name = str(raw.get("name") or raw.get("raw_name") or "").strip()
            if not name:
                return {
                    "success": False,
                    "error": "missing_name",
                    "message": "A new item needs a name.",
                }
            planned.append(
                {
                    "kind": "create",
                    "name": name,
                    "qty": qty,
                    "unit": str(raw.get("unit") or "pcs"),
                    "buy_rate": buy_rate,
                    "location": str(raw.get("location") or _default_location(facts)),
                    "printed": str(raw.get("raw_name") or ""),
                }
            )
            continue

        product_id = str(raw.get("product_id") or "").strip()
        product = facts.by_id(product_id) if product_id else None
        shown_unit = str(raw.get("unit") or "").strip()
        if product is None and raw.get("barcode"):
            product = facts.by_barcode(str(raw.get("barcode")))
        if product is None:
            return {
                "success": False,
                "error": "unknown_product",
                "message": "One of the selected items is not in this shop.",
            }
        if shown_unit and raw.get("product_id") and not units.same_pack(shown_unit, product.unit) and not units.same_label(shown_unit, product.unit):
            # Two boxes were seen and confirmed, and the shop counts pieces by now.
            return _refused(f"{product.name} is counted in {product.unit} now, not in {shown_unit}. Please scan the bill again.", "unit_changed")
        planned.append(
            {
                "kind": "stock_in",
                "product": product,
                "qty": qty,
                "buy_rate": buy_rate,
                "location": str(raw.get("location") or _default_location(facts, product)),
                "printed": str(raw.get("raw_name") or ""),
            }
        )

    if not planned:
        return {"success": False, "error": "no_lines", "message": "Nothing to add."}

    client = _firestore_client()
    # Every bill has a name of its own, so that it can be asked about when no answer came.
    key = idempotency_key or f"server-{uuid.uuid4().hex}"
    claim = {
        "status": "in_progress", "supplier_name": supplier, "bill_number": bill_number, "created_at": datetime.now(timezone.utc),
        # The name on the bill, if the owner wrote another one: the next copy of this bill has it again.
        "printed_supplier": printed_supplier,
    }
    try:
        state, existing = _claim(client, company_id, key, claim)
    except Exception as exc:
        print(f"[bills] no claim: {type(exc).__name__}")
        return _refused("Nothing was added. Please try again.", status_code=503)
    if state == "completed" and isinstance(existing.get("response"), dict):
        return existing["response"]
    if state != "claimed":
        return _refused("This bill is being added right now.", "duplicate_in_flight", status_code=409)

    if client is None:
        outcome = _add_offline(company_id, planned, reason, supplier, bill_number, can_edit_products)
        if outcome["success"]:
            with _offline_commits_lock:
                _offline_commits[(company_id, key)] = {**claim, "status": "completed", "response": outcome}
    else:
        try:
            outcome = _add_all(client, company_id, key, planned, reason, supplier, bill_number, can_edit_products=can_edit_products)
        except Exception as exc:
            outcome = _after_an_error(client, company_id, key, exc)
    if outcome.get("success"):
        _keep_names(company_id, printed_supplier or supplier, planned)
    elif outcome.get("error") != "not_known":
        _let_go(client, company_id, key)
    fact_store.bump(company_id)
    return outcome
