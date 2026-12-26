"""Every change the server itself makes to a shop.

The app makes most changes, with its own rules. These few run here, because older
apps and supplier bills need them. They write through the Admin SDK, which no
security rule looks at, so what the rules and the app would refuse is refused here
again: no permission is looked past (``changes.py``), stock never goes below what
is kept aside, and a total always equals the sum of its places.

Each change reads and writes inside one transaction, so two people at once cannot
lose each other's work.
"""

from __future__ import annotations

import math
import uuid
from collections import defaultdict
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional, Sequence, Tuple

import db
import local_shop
import plan_limits
import units
from facts import ProductFact, fact_store
from place_names import PlaceNames

AI_ACTOR_ID = "ai_agent"
AI_ACTOR_NAME = "Ask AI"


def _client():
    return db.client()


def _company_ref(client, company_id: str):
    return client.collection("companies").document(company_id)


def _is_active_company(company_data: Optional[Dict[str, Any]]) -> bool:
    if not company_data:
        return True
    status = str(company_data.get("status") or "").strip().lower()
    return not status or status == "active"


def _valid_cost(value: Any) -> Optional[float]:
    if value is None or isinstance(value, bool):
        return None
    try:
        n = float(value)
    except (TypeError, ValueError, OverflowError):
        return None
    if not math.isfinite(n) or n < 0:
        return None
    return n


def _require_nonneg_int(value: Any, label: str) -> Tuple[Optional[int], Optional[str]]:
    if value is None or isinstance(value, bool):
        return None, f"{label} must be a non-negative integer"
    try:
        f = float(value)
    except (TypeError, ValueError, OverflowError):
        return None, f"{label} must be a non-negative integer"
    if not math.isfinite(f) or f < 0 or abs(f - round(f)) > 1e-9:
        return None, f"{label} must be a non-negative integer"
    return int(round(f)), None


# Where stock stands in a shop that has written no place down, as in the app
# (default_location.dart). Stock in no place at all is lost at the next change.
USUAL_PLACE = "Shop"


def came_through(ref: Any) -> Optional[bool]:
    """After an error: whether what was written together with [ref] is there. None when nobody can tell.

    The answer of the database can get lost although it has written. "Nothing was changed"
    would then be wrong, and the same thing done again would be done twice."""
    try:
        return bool(ref.get().exists)
    except Exception:
        return None


def _failed(ref: Any, exc: BaseException, what: str) -> Optional[Dict[str, Any]]:
    """What to answer after [exc], or None when it was written all the same."""
    there = came_through(ref)
    print(f"[writes] {what}: {type(exc).__name__}, written: {there}")
    if there:
        return None
    return {"success": False, "unsure": there is None, "error": f"could not {what}"}


def _txn_check_and_patch_usage(client, transaction, company_ref, company_id: str, key: str):
    """Read company status + enforce plan cap inside a transaction."""
    company_snap = company_ref.get(transaction=transaction)
    company_data = (
        (company_snap.to_dict() or {})
        if company_snap is not None and getattr(company_snap, "exists", False)
        else {}
    )
    if not _is_active_company(company_data):
        return None, "This workspace is not active."
    patch, why_not = plan_limits.room_for(client, company_id, company_data, key)
    return (None, why_not) if patch is None else ((company_data, patch), None)


def _plan_location_changes(
    loc_map: Dict[str, int],
    held_map: Dict[str, int],
    delta: int,
    location: Optional[str],
) -> Tuple[Optional[Dict[str, int]], Optional[str]]:
    """Work out the new per-location holdings, or explain why it can't be done.

    `quantity` and `locationQuantities` are both read by the app, so they must
    never disagree. The previous version clamped a location at zero and threw
    the remainder away, which left a product whose total said one thing and
    whose shelves said another.
    """
    updated = dict(loc_map)

    if location:
        on_hand = int(updated.get(location, 0))
        if delta < 0:
            free = on_hand - int(held_map.get(location, 0))
            if free < abs(delta):
                return None, (
                    f"only {max(0, free)} units are free at {location}"
                    + (
                        f" ({on_hand} there, {held_map.get(location, 0)} reserved)"
                        if held_map.get(location)
                        else f" (it holds {on_hand})"
                    )
                )
        updated[location] = on_hand + delta
        return updated, None

    if not updated:
        return updated, None

    if delta >= 0:
        # Additions land in one place: the busiest holding.
        target = max(updated, key=lambda k: updated[k])
        updated[target] = updated[target] + delta
        return updated, None

    # Deductions draw from the largest holding first and spill into the next,
    # so a request spanning several locations stays balanced.
    remaining = abs(delta)
    for name in sorted(updated, key=lambda k: -updated[k]):
        if remaining <= 0:
            break
        free = int(updated[name]) - int(held_map.get(name, 0))
        take = max(0, min(free, remaining))
        updated[name] = int(updated[name]) - take
        remaining -= take

    if remaining > 0:
        return None, (
            f"only {abs(delta) - remaining} units are free across all locations"
        )
    return updated, None


def _transaction_payload(
    product: ProductFact,
    tx_type: str,
    quantity: int,
    reason: str,
    now: datetime,
    location: str = "",
    vendor_id: str = "",
    vendor_name: str = "",
    unit_cost: Optional[float] = None,
    cost_price: Optional[float] = None,
    cost_price_provided: bool = False,
) -> Dict[str, Any]:
    payload = {
        "productId": product.id,
        "productName": product.name,
        "type": tx_type,
        "quantity": abs(int(quantity)),
        "location": location or product.location or "",
        "reason": reason,
        "userId": AI_ACTOR_ID,
        "userName": AI_ACTOR_NAME,
        "date": now,
        "vendorId": vendor_id or product.vendor_id or "",
        "vendorName": vendor_name or product.vendor_name or "",
    }
    if tx_type == "adjustment":
        # Three more or three less: history and the sums about selling cannot tell otherwise.
        payload["quantityDelta"] = int(quantity)
    # Outbound rows freeze live cost at sale; omit when cost is missing so an
    # unknown historical cost is never masqueraded as 0.0.
    effective_cost = _valid_cost(cost_price if cost_price_provided else product.cost_price)
    valid_unit_cost = _valid_cost(unit_cost)
    if tx_type in ("stock_out", "damage"):
        if effective_cost is not None:
            payload["unitCostAtSale"] = effective_cost
    elif valid_unit_cost is not None and valid_unit_cost > 0:
        payload["unitCost"] = valid_unit_cost
    elif tx_type == "stock_in" and effective_cost is not None and effective_cost > 0:
        payload["unitCost"] = effective_cost
    return payload


def _apply_delta(
    client,
    company_id: str,
    product: ProductFact,
    delta: int,
    location: Optional[str] = None,
    *,
    target_stock: Optional[int] = None,
    tx_type: Optional[str] = None,
    reason: str = "",
    unit_cost: Optional[float] = None,
    update_product_cost: bool = True,
    vendor_name: str = "",
) -> Dict[str, Any]:
    """Atomically move stock by `delta` (or set to `target_stock` for audits)
    and write the matching transaction document in the same transaction.

    Three things have to hold, and each of them was violated before:
      * stock never drops below what is reserved (the app caps dispatch at
        `availableQuantity`, so the assistant must too);
      * `quantity` always equals the sum of `locationQuantities`;
      * a product whose numbers already disagree is reported, not written over.
    """
    from firebase_admin import firestore

    company_ref = _company_ref(client, company_id)
    ref = company_ref.collection("products").document(product.id)
    tx_ref = company_ref.collection("transactions").document()
    asked = (location or "").strip()

    @firestore.transactional
    def _txn(transaction):
        company_snap = company_ref.get(transaction=transaction)
        if company_snap is not None and getattr(company_snap, "exists", False):
            if not _is_active_company(company_snap.to_dict() or {}):
                return {"ok": False, "error": "This workspace is not active."}
        snapshot = ref.get(transaction=transaction)
        if not snapshot.exists:
            return {"ok": False, "error": "product no longer exists"}
        data = snapshot.to_dict() or {}
        live_cost = data.get("costPrice")
        old = int(data.get("quantity", 0) or 0)
        held = max(0, int(data.get("heldQuantity", 0) or 0))
        called = PlaceNames.of_shop(company_snap)
        location = called.of(asked)
        loc_map = called.counts(data.get("locationQuantities"))
        held_map = called.counts(data.get("heldLocationQuantities"))

        # The preview worked the amount out in the unit the product was counted
        # in then. If Settings has since converted it ("box" to "pcs"), the
        # same number now means something ten times smaller.
        counted_in = str(data.get("baseUnit") or data.get("unit") or "pcs")
        if not units.same_label(counted_in, product.unit):
            return {
                "ok": False,
                "old_stock": old,
                "error": (
                    f"{product.name} is now counted in {counted_in}, not "
                    f"{product.unit}. Ask again so the amount is worked out "
                    f"in {counted_in}."
                ),
            }

        # Refuse to build on numbers that already contradict each other.
        if loc_map and sum(loc_map.values()) != old:
            return {
                "ok": False,
                "old_stock": old,
                "error": (
                    f"this product's totals disagree — it says {old} units overall "
                    f"but its locations add up to {sum(loc_map.values())} "
                    f"({', '.join(f'{k}: {v}' for k, v in loc_map.items())}). "
                    f"Fix that first so the change lands on a sound number."
                ),
            }

        eff_delta = (
            target_stock - (int(loc_map.get(location, 0)) if location else old)
            if target_stock is not None
            else delta
        )
        if target_stock is not None and eff_delta == 0:
            return {
                "ok": True,
                "old_stock": old,
                "new_stock": old,
                "delta": 0,
                "location": location,
                "locations": loc_map,
            }

        new = old + eff_delta
        if new < 0:
            return {
                "ok": False,
                "error": f"insufficient stock: {old} on hand, tried to remove {abs(eff_delta)}",
                "old_stock": old,
            }

        available = max(0, old - held)
        if eff_delta < 0 and abs(eff_delta) > available:
            return {
                "ok": False,
                "old_stock": old,
                "error": (
                    f"{old} units on hand but {held} are reserved for orders, "
                    f"so only {available} can be deducted"
                ),
            }

        updated_locs, problem = _plan_location_changes(loc_map, held_map, eff_delta, location)
        if problem:
            return {"ok": False, "old_stock": old, "error": problem}

        now = datetime.now(timezone.utc)
        update: Dict[str, Any] = {
            "quantity": new,
            "updatedAt": now,
            "updatedBy": AI_ACTOR_ID,
            "updatedByName": AI_ACTOR_NAME,
        }
        if updated_locs:
            if sum(updated_locs.values()) != new:
                return {
                    "ok": False,
                    "old_stock": old,
                    "error": "internal check failed: locations would not match the total",
                }
            update["locationQuantities"] = updated_locs
        valid_unit_cost = _valid_cost(unit_cost)
        if update_product_cost and valid_unit_cost is not None and valid_unit_cost > 0:
            update["costPrice"] = valid_unit_cost
        if vendor_name:
            update["lastVendorName"] = vendor_name

        transaction.update(ref, update)
        if tx_type:
            transaction.set(
                tx_ref,
                _transaction_payload(
                    product, tx_type, eff_delta, reason, now,
                    location=location or product.location,
                    vendor_name=vendor_name,
                    unit_cost=valid_unit_cost,
                    cost_price=live_cost,
                    cost_price_provided=True,
                ),
            )
        return {
            "ok": True,
            "old_stock": old,
            "new_stock": new,
            "delta": eff_delta,
            "location": location,
            "locations": updated_locs,
        }

    try:
        return _txn(client.transaction())
    except Exception as exc:
        bad = _failed(tx_ref, exc, "change the stock") if tx_type else {"error": "could not change the stock", "unsure": True}
        if bad is not None:
            return {"ok": False, "error": bad["error"], "unsure": bad["unsure"]}
        now, moved = ref.get().to_dict() or {}, tx_ref.get().to_dict() or {}
        change = int(moved.get("quantityDelta") or delta)
        after = int(now.get("quantity") or 0)
        return {"ok": True, "old_stock": after - change, "new_stock": after, "delta": change, "location": asked, "locations": now.get("locationQuantities") or {}}


def _offline(
    company_id: str, product: ProductFact, delta: int, reason: str, location: str = "", kind: str = "", unit_cost: Optional[float] = None,
) -> Dict[str, Any]:
    """The same move of stock in a made-up shop."""
    doc = local_shop.product(company_id, product.id)
    if doc is None:
        return {"success": False, "error": "product no longer exists"}
    old, held = int(doc.get("quantity") or 0), int(doc.get("heldQuantity") or 0)
    if delta < 0 and old - held < -delta:
        return {"success": False, "error": f"only {max(0, old - held)} are free"}
    places, problem = _plan_location_changes(dict(doc.get("locationQuantities") or {}), dict(doc.get("heldLocationQuantities") or {}), delta, location or None)
    if problem:
        return {"success": False, "error": problem}
    doc["quantity"], doc["locationQuantities"] = old + delta, places or {}
    if unit_cost:
        doc["costPrice"] = unit_cost
    local_shop.rows(company_id, "transactions").append({
        "id": uuid.uuid4().hex, "productId": product.id, "productName": product.name, "quantity": abs(delta), "reason": reason,
        "type": kind or ("stock_in" if delta > 0 else "stock_out"), "quantityDelta": delta, "location": location,
        "date": datetime.now(timezone.utc),
    })
    fact_store.bump(company_id)
    return {
        "success": True, "product_name": product.name, "barcode": product.barcode, "old_stock": old, "new_stock": old + delta,
        "qty_change": delta, "location": location or product.location,
    }


# ---------------------------------------------------------------------------
# Public operations
# ---------------------------------------------------------------------------

def update_stock(
    product: ProductFact,
    qty_change: int,
    reason: str = "AI adjustment",
    company_id: str = "default",
    location: Optional[str] = None,
    unit_cost: Optional[float] = None,
    vendor_name: str = "",
    update_product_cost: bool = True,
) -> Dict[str, Any]:
    if isinstance(qty_change, bool):
        return {"success": False, "error": "quantity change must be an integer"}
    try:
        qty_change = int(qty_change)
    except (TypeError, ValueError, OverflowError):
        return {"success": False, "error": "quantity change must be an integer"}
    if qty_change == 0:
        return {"success": False, "error": "quantity change cannot be zero"}
    valid_unit_cost: Optional[float] = None
    if unit_cost is not None:
        valid_unit_cost = _valid_cost(unit_cost)
        if valid_unit_cost is None:
            return {"success": False, "error": "unit cost must be a finite non-negative number"}

    client = _client()
    if client is None:
        return _offline(company_id, product, qty_change, reason, (location or "").strip(), "damage" if qty_change < 0 and "damage" in reason.lower() else "",
                        valid_unit_cost if update_product_cost else None)

    # Goods that came to replace damaged ones have come in.
    tx_type = "stock_in" if qty_change > 0 else "damage" if "damage" in reason.lower() else "stock_out"
    result = _apply_delta(
        client, company_id, product, qty_change, location,
        tx_type=tx_type, reason=reason, unit_cost=valid_unit_cost,
        update_product_cost=update_product_cost, vendor_name=vendor_name,
    )
    if not result.get("ok"):
        return {"success": False, "error": result.get("error", "update failed"), "unsure": bool(result.get("unsure"))}

    fact_store.bump(company_id)

    return {
        "success": True,
        "product_name": product.name,
        "barcode": product.barcode,
        "old_stock": result["old_stock"],
        "new_stock": result["new_stock"],
        "qty_change": qty_change,
        "location": result.get("location") or product.location,
    }


def create_orders(
    lines: Sequence[Tuple[ProductFact, int]], company_id: str = "default", supplier_name: str = "", supplier_id: str = "",
) -> List[Dict[str, Any]]:
    """Draft orders for [lines], one for each supplier, and what became of each.

    Twenty products from two suppliers are two orders, as they would be on paper.
    With [supplier_name] all of it goes to that one.
    """
    by_supplier: Dict[Tuple[str, str], List[Tuple[ProductFact, int]]] = defaultdict(list)
    for product, quantity in lines:
        if int(quantity) > 0:
            key = (supplier_id, supplier_name) if supplier_name else (product.vendor_id or "", product.vendor_name or "")
            by_supplier[key].append((product, int(quantity)))
    made: List[Dict[str, Any]] = []
    for (vendor_id, supplier), rows in by_supplier.items():
        made.append(_order(company_id, vendor_id, supplier, rows))
        if made[-1].get("unsure"):
            break                                # the database does not answer: no further tries in the dark
    return made


def _next_paper_number(papers: Any, transaction: Any) -> Optional[int]:
    """The number of the next order: one more than the highest, as `nextPaperNumber` in the app.

    Old orders have none, so in a shop from before the numbers they are counted. None when it
    cannot be found out: the order is saved all the same, and is called by its letters.
    """
    try:
        last = list(papers.order_by("number", direction="DESCENDING").limit(1).stream(transaction=transaction))
        highest = (last[0].to_dict() or {}).get("number") if last else None
        if isinstance(highest, (int, float)):
            return int(highest) + 1
        return int(papers.count().get(transaction=transaction)[0][0].value) + 1
    except Exception as exc:
        print(f"[writes] number: {type(exc).__name__}")
        return None


def _order(company_id: str, vendor_id: str, supplier: str, rows: List[Tuple[ProductFact, int]]) -> Dict[str, Any]:
    now = datetime.now(timezone.utc)
    total = round(sum(n * p.cost_price for p, n in rows), 2)
    order_id = f"PO-{int(now.timestamp())}-{uuid.uuid4().hex[:4]}"
    done = {
        "success": True, "po_id": order_id, "supplier": supplier, "total_cost": total,
        "lines": [{"product_id": p.id, "name": p.name, "quantity": n} for p, n in rows],
    }
    body = {
        "vendorId": vendor_id,
        "vendorName": supplier or "Supplier not set",
        "status": "draft",
        "items": [
            {"productId": p.id, "productName": p.name, "quantity": n, "receivedQuantity": 0,
             "unitPrice": float(p.cost_price or 0.0), "receivedLocation": ""}
            for p, n in rows
        ],
        "totalAmount": total,
        "expectedDate": now + timedelta(days=max([1, *(p.lead_time_days for p, _ in rows)])),
        "notes": "Made with Nova",
        "invoiceId": "", "originInvoiceId": "",
        "createdBy": AI_ACTOR_ID, "createdByName": AI_ACTOR_NAME, "createdAt": now, "updatedAt": now,
    }
    client = _client()
    if client is None:
        papers = local_shop.rows(company_id, "purchaseOrders")
        number = max([len(papers), *(int(p.get("number") or 0) for p in papers)]) + 1
        papers.append({"id": order_id, **body, "number": number})
        fact_store.bump(company_id)
        return done
    company_ref = _company_ref(client, company_id)
    try:
        from firebase_admin import firestore

        @firestore.transactional
        def _txn(transaction):
            checked, err = _txn_check_and_patch_usage(client, transaction, company_ref, company_id, plan_limits.PURCHASE_ORDERS)
            if err:
                return err
            papers = company_ref.collection("purchaseOrders")
            number = _next_paper_number(papers, transaction)
            transaction.set(papers.document(order_id), {**body, **({"number": number} if number else {})})
            transaction.update(company_ref, checked[1])
            return None

        err = _txn(client.transaction())
    except Exception as exc:
        bad = _failed(company_ref.collection("purchaseOrders").document(order_id), exc, "save the order")
        fact_store.bump(company_id)
        return done if bad is None else {**done, **bad}
    fact_store.bump(company_id)
    return {**done, "success": False, "error": err} if err else done


def audit_inventory(
    product: ProductFact,
    actual_stock: int,
    notes: str = "Physical audit",
    company_id: str = "default",
    location: Optional[str] = None,
) -> Dict[str, Any]:
    """Set stock to a physically counted quantity.

    An audit states an absolute number, which is ambiguous when the product sits
    in several places — "there are 100" says nothing about how they are split.
    Rather than guess, ask which location was counted.
    """
    actual_stock = max(0, int(actual_stock))
    stocked = [loc for loc, qty in product.location_quantities.items() if qty > 0]
    if not location and len(stocked) > 1:
        return {
            "success": False,
            "needs_location": True,
            "locations": stocked,
            "error": (
                f"{product.name} is stored in {len(stocked)} places "
                f"({', '.join(stocked)}). Which one did you count?"
            ),
        }
    if not location and len(stocked) == 1:
        location = stocked[0]

    client = _client()
    if client is None:
        delta = actual_stock - (product.location_quantities.get(location, 0) if location else product.quantity)
        res = _offline(company_id, product, delta, f"Audit: {notes}", location or "", "adjustment") if delta else {"success": True, "old_stock": product.quantity}
        return {**res, "product_name": product.name, "actual_stock": actual_stock, "discrepancy": delta}

    result = _apply_delta(
        client, company_id, product, 0, location,
        target_stock=actual_stock, tx_type="adjustment", reason=f"Audit: {notes}",
    )
    if not result.get("ok"):
        return {"success": False, "error": result.get("error", "audit failed"), "unsure": bool(result.get("unsure"))}

    delta = int(result["delta"])
    if delta == 0:
        return {
            "success": True,
            "product_name": product.name,
            "barcode": product.barcode,
            "actual_stock": actual_stock,
            "discrepancy": 0,
            "note": "Counted quantity matches the system — nothing to adjust.",
        }

    fact_store.bump(company_id)
    return {
        "success": True,
        "product_name": product.name,
        "barcode": product.barcode,
        "old_stock": result["old_stock"],
        "actual_stock": actual_stock,
        "discrepancy": delta,
    }


def transfer_stock(
    product: ProductFact,
    from_location: str,
    to_location: str,
    qty: int,
    company_id: str = "default",
) -> Dict[str, Any]:
    qty = int(qty)
    if qty <= 0:
        return {"success": False, "error": "transfer quantity must be positive"}
    if from_location.strip() == to_location.strip():
        return {"success": False, "error": "source and destination locations must be different"}

    available_at_source = product.location_quantities.get(from_location)
    if available_at_source is not None and available_at_source < qty:
        return {
            "success": False,
            "error": f"only {available_at_source} units at {from_location}",
        }
    if product.quantity < qty:
        return {"success": False, "error": f"only {product.quantity} units on hand"}

    client = _client()
    if client is None:
        doc = local_shop.product(company_id, product.id)
        places = dict((doc or {}).get("locationQuantities") or {})
        if doc is None or places.get(from_location, 0) < qty:
            return {"success": False, "error": f"only {places.get(from_location, 0)} units at {from_location}"}
        places[from_location] -= qty
        places[to_location] = places.get(to_location, 0) + qty
        doc["locationQuantities"] = places
        fact_store.bump(company_id)
        return {"success": True, "product_name": product.name, "from_location": from_location, "to_location": to_location, "qty": qty}

    from firebase_admin import firestore

    company_ref = _company_ref(client, company_id)
    ref = company_ref.collection("products").document(product.id)
    tx_ref = company_ref.collection("transactions").document()

    @firestore.transactional
    def _txn(transaction):
        company_snap = company_ref.get(transaction=transaction)
        if company_snap is not None and getattr(company_snap, "exists", False):
            if not _is_active_company(company_snap.to_dict() or {}):
                return {"ok": False, "error": "This workspace is not active."}
        snapshot = ref.get(transaction=transaction)
        if not snapshot.exists:
            return {"ok": False, "error": "product no longer exists"}
        data = snapshot.to_dict() or {}
        called = PlaceNames.of_shop(company_snap)
        loc_map = called.counts(data.get("locationQuantities"))
        held_map = called.counts(data.get("heldLocationQuantities"))
        source = loc_map.get(from_location, 0)
        held_at_source = max(0, held_map.get(from_location, 0))
        free_at_source = source - held_at_source
        if free_at_source < qty:
            return {
                "ok": False,
                "error": (
                    f"only {max(0, free_at_source)} units are free at {from_location}"
                    + (
                        f" ({source} there, {held_at_source} reserved)"
                        if held_at_source
                        else ""
                    )
                ),
            }
        now = datetime.now(timezone.utc)
        loc_map[from_location] = source - qty
        loc_map[to_location] = loc_map.get(to_location, 0) + qty
        transaction.update(
            ref,
            {"locationQuantities": loc_map, "updatedAt": now},
        )
        transaction.set(
            tx_ref,
            _transaction_payload(
                product,
                "transfer",
                qty,
                f"Transfer {from_location} to {to_location}",
                now,
                location=to_location,
            ),
        )
        return {"ok": True}

    try:
        result = _txn(client.transaction())
    except Exception as exc:
        bad = _failed(tx_ref, exc, "move the stock")
        if bad is not None:
            return bad
        result = {"ok": True}
    if not result.get("ok"):
        return {"success": False, "error": result.get("error", "transfer failed")}
    fact_store.bump(company_id)
    return {
        "success": True,
        "product_name": product.name,
        "from_location": from_location,
        "to_location": to_location,
        "qty": qty,
    }


def set_min_threshold(
    product: ProductFact, new_threshold: int, company_id: str = "default"
) -> Dict[str, Any]:
    new_threshold = max(0, int(new_threshold))
    client = _client()
    if client is None:
        doc = local_shop.product(company_id, product.id)
        if doc is None:
            return {"success": False, "error": "product no longer exists"}
        doc["lowStockThreshold"] = new_threshold
        fact_store.bump(company_id)
        return {"success": True, "product_name": product.name, "barcode": product.barcode, "old_threshold": product.min_threshold, "new_threshold": new_threshold}

    try:
        company_ref = _company_ref(client, company_id)
        company_snap = company_ref.get()
        if company_snap is not None and getattr(company_snap, "exists", False):
            if not _is_active_company(company_snap.to_dict() or {}):
                return {"success": False, "error": "This workspace is not active."}
        # An update, so that a product deleted meanwhile does not come back as a limit alone.
        company_ref.collection("products").document(product.id).update(
            {"lowStockThreshold": new_threshold, "updatedAt": datetime.now(timezone.utc)}
        )
    except Exception as exc:
        print(f"[writes] limit: {type(exc).__name__}")
        return {"success": False, "error": "could not save the limit"}

    fact_store.bump(company_id)
    return {
        "success": True,
        "product_name": product.name,
        "barcode": product.barcode,
        "old_threshold": product.min_threshold,
        "new_threshold": new_threshold,
    }


# ---------------------------------------------------------------------------
# Product creation
# ---------------------------------------------------------------------------

def new_product_document(
    company: Dict[str, Any], now: datetime, *, name: str, quantity: int, location: str, barcode: str = "", low_stock_threshold: int = 10, category_id: str = "",
    category_name: str = "", cost_price: float = 0.0, selling_price: float = 0.0, unit: str = "", brand: str = "", size: str = "", description: str = "", vendor_name: str = "",
) -> Dict[str, Any]:
    """A product in the exact shape ProductModel expects, with every field the app reads."""
    rules = units.rules_from_settings((company.get("settings") or {}).get("unitConversions"))
    return {
        "name": name, "barcode": barcode or "", "quantity": quantity, "heldQuantity": 0,
        "locationQuantities": {location: quantity} if location else {}, "heldLocationQuantities": {}, "lowStockThreshold": low_stock_threshold,
        "categoryId": category_id or "", "categoryName": category_name or "", "costPrice": cost_price, "sellingPrice": selling_price,
        "company": brand or "", "size": size or "", "description": description or "",
        **units.units_for_new_product(rules, unit, category_id=category_id, company=brand, size=size),
        "preferredVendorId": "", "preferredVendorName": vendor_name or "", "lastVendorId": "", "lastVendorName": "", "vendorPrices": {},
        "createdAt": now, "updatedAt": now, "createdBy": AI_ACTOR_ID, "createdByName": AI_ACTOR_NAME, "updatedBy": AI_ACTOR_ID, "updatedByName": AI_ACTOR_NAME,
    }


def opening_stock(product_id: str, document: Dict[str, Any], now: datetime, location: str, vendor_name: str, reason: str) -> Dict[str, Any]:
    """The first entry in the history of a new product, so that its stock did not come from nowhere."""
    made = ProductFact(id=product_id, barcode=document["barcode"] or product_id, name=document["name"], quantity=document["quantity"], location=location)
    cost = document["costPrice"]
    return _transaction_payload(made, "stock_in", document["quantity"], reason, now, location=location, vendor_name=vendor_name, unit_cost=cost if cost > 0 else None)


def create_product(
    company_id: str,
    name: str,
    quantity: int,
    location: str,
    barcode: str = "",
    category_id: str = "",
    category_name: str = "",
    cost_price: float = 0.0,
    selling_price: float = 0.0,
    low_stock_threshold: int = 10,
    unit: str = "",
    brand: str = "",
    size: str = "",
    description: str = "",
    vendor_name: str = "",
) -> Dict[str, Any]:
    """Create a product, in the exact shape ProductModel expects.

    The document is written with every field the app reads, `quantity` in
    agreement with `locationQuantities`, and an opening `stock_in` transaction
    so the new stock appears in history and counts toward demand from day one.
    """
    name = (name or "").strip()
    if not name:
        return {"success": False, "error": "a product name is required"}
    qty_int, qty_err = _require_nonneg_int(quantity, "quantity")
    if qty_err or qty_int is None:
        return {"success": False, "error": qty_err or "quantity must be a non-negative integer"}
    quantity = qty_int
    threshold_int, threshold_err = _require_nonneg_int(low_stock_threshold, "low_stock_threshold")
    if threshold_err or threshold_int is None:
        return {"success": False, "error": threshold_err or "low_stock_threshold must be a non-negative integer"}
    low_stock_threshold = threshold_int
    cost_val = _valid_cost(cost_price)
    if cost_val is None:
        return {"success": False, "error": "cost price must be a finite non-negative number"}
    sell_val = _valid_cost(selling_price)
    if sell_val is None:
        return {"success": False, "error": "selling price must be a finite non-negative number"}
    cost_price = cost_val
    selling_price = sell_val
    location = (location or "").strip()

    client = _client()
    if client is None:
        new_id = f"p_{uuid.uuid4().hex[:10]}"
        local_shop.rows(company_id, "products").append({
            "id": new_id, "barcode": barcode, "name": name, "quantity": quantity, "lowStockThreshold": low_stock_threshold,
            "categoryId": category_id, "categoryName": category_name, "costPrice": cost_price, "sellingPrice": selling_price,
            "locationQuantities": {location: quantity} if location else {}, "baseUnit": unit or "pcs", "company": brand, "size": size,
            "preferredVendorName": vendor_name, "createdAt": datetime.now(timezone.utc),
        })
        fact_store.bump(company_id)
        return {"success": True, "product_name": name, "barcode": barcode or new_id, "product_id": new_id, "quantity": quantity, "location": location, "category": category_name}

    now = datetime.now(timezone.utc)
    company_ref = _company_ref(client, company_id)
    doc = company_ref.collection("products").document()
    tx_ref = company_ref.collection("transactions").document()
    try:
        from firebase_admin import firestore

        @firestore.transactional
        def _txn(transaction):
            checked, err = _txn_check_and_patch_usage(
                client, transaction, company_ref, company_id, plan_limits.PRODUCTS
            )
            if err:
                return None, err
            company_data, usage_patch = checked
            payload = new_product_document(
                company_data, now, name=name, barcode=barcode, quantity=quantity, location=location, low_stock_threshold=low_stock_threshold, category_id=category_id,
                category_name=category_name, cost_price=cost_price, selling_price=selling_price, unit=unit, brand=brand, size=size, description=description, vendor_name=vendor_name,
            )
            transaction.set(doc, payload)
            if quantity > 0:
                transaction.set(tx_ref, opening_stock(doc.id, payload, now, location, vendor_name, "Opening stock (created via Ask AI)"))
            transaction.update(company_ref, usage_patch)
            return payload, None

        payload, err = _txn(client.transaction())
        if err or payload is None:
            return {"success": False, "error": err or "could not create the product"}
    except Exception as exc:
        bad = _failed(doc, exc, "create the product")
        if bad is not None:
            return bad

    fact_store.bump(company_id)
    return {
        "success": True,
        "product_id": doc.id,
        "product_name": name,
        "barcode": barcode or "",
        "quantity": quantity,
        "location": location,
        "category": category_name,
    }
