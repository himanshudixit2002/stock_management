"""
Mutation layer — every write the agent can perform.

Two things were wrong with the old write path:

1. It looked products up in a local JSON store keyed by barcode, while the app
   keys everything by Firestore document id. When the local copy was stale or
   missing, writes landed on the wrong SKU or silently no-op'd.
2. It wrote transaction documents with `timestamp` / `performedBy`, but the app
   reads `date` / `userId` / `userName`. AI-created movements therefore showed
   up with the wrong date and no attribution — and corrupted the very ledger the
   fact layer now derives demand from.

Writes here go straight to Firestore against the real document id carried on a
ProductFact, inside a transaction so concurrent updates cannot lose each other
or drive stock negative.
"""

from __future__ import annotations

import itertools
import os
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, Optional, Tuple

import plan_limits
import units
from facts import ProductFact, fact_store

AI_ACTOR_ID = "ai_agent"
AI_ACTOR_NAME = "Ask AI"


def _client():
    try:
        from inventory_db import db_firestore

        return db_firestore
    except Exception:
        return None


def _company_ref(client, company_id: str):
    return client.collection("companies").document(company_id)


def _limit_error(client, company_id: str, key: str) -> Optional[Dict[str, Any]]:
    """Refuse a create that would cross the workspace plan cap.

    Admin SDK writes skip firestore.rules, so this is the check that still
    runs for Nova. A missing ``counts`` map is measured from the collection
    itself rather than treated as zero.
    """
    try:
        plan_limits.enforce_create(client, company_id, key)
        return None
    except plan_limits.PlanLimitError as exc:
        return {"success": False, "error": exc.message}


def _record_usage(client, company_id: str, key: str) -> None:
    """Keep ``companies/{cid}.counts`` in step after a successful create."""
    try:
        company = plan_limits.read_company(client, company_id)
        current = plan_limits.current_usage(client, company_id, company, key)
        plan_limits.record_usage(client, company_id, key, current, company)
    except Exception as exc:
        print(f"[writes] usage counter update failed: {exc}")


def _log_ledger(company_id: str, entry: Dict[str, Any]) -> None:
    """Keep the local action ledger in step so the audit-log answer still works."""
    try:
        from inventory_db import db_instance

        entry = dict(entry)
        entry.setdefault("timestamp", datetime.now(timezone.utc).isoformat())
        db_instance._get_company(company_id)["action_ledger"].append(entry)
        db_instance._save()
    except Exception as exc:
        print(f"[writes] ledger append failed: {exc}")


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
    # Outbound rows freeze the cost at sale. Inbound rows record the purchase
    # rate as `unitCost` so a later sale can snapshot a real number, without
    # pretending a receipt is a sale.
    if tx_type in ("stock_out", "damage"):
        payload["unitCostAtSale"] = float(product.cost_price)
    elif unit_cost is not None:
        payload["unitCost"] = float(unit_cost)
    elif tx_type == "stock_in" and product.cost_price:
        payload["unitCost"] = float(product.cost_price)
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
    location = (location or "").strip()

    @firestore.transactional
    def _txn(transaction):
        snapshot = ref.get(transaction=transaction)
        if not snapshot.exists:
            return {"ok": False, "error": "product no longer exists"}
        data = snapshot.to_dict() or {}
        old = int(data.get("quantity", 0) or 0)
        held = max(0, int(data.get("heldQuantity", 0) or 0))
        loc_map = {
            str(k): int(v or 0)
            for k, v in (data.get("locationQuantities") or {}).items()
        }
        held_map = {
            str(k): int(v or 0)
            for k, v in (data.get("heldLocationQuantities") or {}).items()
        }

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
        if unit_cost is not None and unit_cost > 0:
            update["costPrice"] = float(unit_cost)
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
                    unit_cost=unit_cost,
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

    return _txn(client.transaction())


def _offline(company_id: str, product: ProductFact, delta: int, reason: str) -> Dict[str, Any]:
    from inventory_db import db_instance

    return db_instance.update_stock(
        product.barcode, delta, reason, company_id=company_id
    )


def _offline_cost(company_id: str, product: ProductFact, cost_price: float) -> None:
    from inventory_db import db_instance

    company = db_instance._get_company(company_id)
    record = company["products"].get(product.barcode)
    if not record:
        record = db_instance.find_product_by_name(product.barcode, company_id=company_id)
    if not record:
        return
    record["cost_price"] = float(cost_price)
    company["products"][record.get("barcode") or product.barcode] = record
    db_instance._save()


def update_cost_price(
    product: ProductFact,
    cost_price: float,
    company_id: str = "default",
    unit_cost: Optional[float] = None,
) -> Dict[str, Any]:
    """Write the purchase rate onto the product's live `costPrice`.

    Sales freeze `unitCostAtSale` from this field, so a receipt that never
    updates it leaves every later margin looking at yesterday's cost.
    """
    cost_price = float(cost_price or 0.0)
    if cost_price < 0:
        return {"success": False, "error": "cost price cannot be negative"}

    client = _client()
    if client is None or os.environ.get("OFFLINE_MODE") == "1":
        _offline_cost(company_id, product, cost_price)
        fact_store.bump(company_id)
        return {"success": True, "cost_price": cost_price, "offline": True}

    try:
        ref = _company_ref(client, company_id).collection("products").document(product.id)
        ref.update(
            {
                "costPrice": cost_price,
                "updatedAt": datetime.now(timezone.utc),
                "updatedBy": AI_ACTOR_ID,
                "updatedByName": AI_ACTOR_NAME,
            }
        )
    except Exception as exc:
        return {"success": False, "error": f"could not update cost price: {exc}"}

    fact_store.bump(company_id)
    return {"success": True, "cost_price": cost_price, "unit_cost": unit_cost}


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
) -> Dict[str, Any]:
    qty_change = int(qty_change)
    if qty_change == 0:
        return {"success": False, "error": "quantity change cannot be zero"}

    client = _client()
    if client is None or os.environ.get("OFFLINE_MODE") == "1":
        res = _offline(company_id, product, qty_change, reason)
        if res.get("success") and unit_cost is not None and unit_cost > 0:
            _offline_cost(company_id, product, unit_cost)
        fact_store.bump(company_id)
        return res

    tx_type = "stock_in" if qty_change > 0 else "stock_out"
    if "damage" in reason.lower():
        tx_type = "damage"
    result = _apply_delta(
        client, company_id, product, qty_change, location,
        tx_type=tx_type, reason=reason, unit_cost=unit_cost, vendor_name=vendor_name,
    )
    if not result.get("ok"):
        return {"success": False, "error": result.get("error", "update failed")}

    entry = {
        "action": "update_stock",
        "barcode": product.barcode,
        "product_name": product.name,
        "old_stock": result["old_stock"],
        "new_stock": result["new_stock"],
        "qty_change": qty_change,
        "reason": reason,
    }
    _log_ledger(company_id, entry)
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


_po_counter = itertools.count(1)


def create_purchase_order(
    product: ProductFact,
    reorder_qty: int,
    supplier_name: str = "",
    company_id: str = "default",
) -> Dict[str, Any]:
    reorder_qty = int(reorder_qty)
    if reorder_qty <= 0:
        return {"success": False, "error": "reorder quantity must be positive"}

    now = datetime.now(timezone.utc)
    # A second-resolution timestamp alone collided: raising POs for every
    # low-stock product in one bulk action produced a dozen orders sharing an
    # id, which the ledger then read as one order rewritten twelve times.
    po_id = f"PO-{int(now.timestamp())}-{next(_po_counter):03d}"
    total_cost = round(reorder_qty * product.cost_price, 2)
    supplier = supplier_name or product.vendor_name or "Default Supplier"

    client = _client()
    if client is not None and os.environ.get("OFFLINE_MODE") != "1":
        blocked = _limit_error(client, company_id, plan_limits.PURCHASE_ORDERS)
        if blocked:
            return blocked
        expected = now + timedelta(days=max(1, int(product.lead_time_days or 3)))
        po_ref = _company_ref(client, company_id).collection("purchaseOrders").document(po_id)
        try:
            po_ref.set(
                {
                    "vendorId": product.vendor_id or "",
                    "vendorName": supplier,
                    "status": "draft",
                    "items": [
                        {
                            "productId": product.id,
                            "productName": product.name,
                            "quantity": reorder_qty,
                            "receivedQuantity": 0,
                            "unitPrice": float(product.cost_price or 0.0),
                            "receivedLocation": "",
                        }
                    ],
                    "totalAmount": total_cost,
                    "expectedDate": expected,
                    "notes": "Drafted via Ask AI",
                    "invoiceId": "",
                    "originInvoiceId": "",
                    "createdBy": AI_ACTOR_ID,
                    "createdByName": AI_ACTOR_NAME,
                    "createdAt": now,
                    "updatedAt": now,
                }
            )
        except Exception as exc:
            return {"success": False, "error": f"could not save purchase order: {exc}"}
        _record_usage(client, company_id, plan_limits.PURCHASE_ORDERS)

    entry = {
        "action": "create_purchase_order",
        "po_id": po_id,
        "barcode": product.barcode,
        "product_name": product.name,
        "reorder_qty": reorder_qty,
        "supplier": supplier,
        "unit_cost": product.cost_price,
        "total_cost": total_cost,
        "status": "DRAFT",
    }
    _log_ledger(company_id, entry)

    return {
        "success": True,
        "po_id": po_id,
        "product_name": product.name,
        "barcode": product.barcode,
        "reorder_qty": reorder_qty,
        "supplier": supplier,
        "total_cost": total_cost,
        "note": "Purchase order drafted. Stock updates when the delivery is received.",
    }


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
    if client is None or os.environ.get("OFFLINE_MODE") == "1":
        from inventory_db import db_instance

        res = db_instance.audit_inventory(
            product.barcode, actual_stock, notes, company_id=company_id
        )
        fact_store.bump(company_id)
        return res

    result = _apply_delta(
        client, company_id, product, 0, location,
        target_stock=actual_stock, tx_type="adjustment", reason=f"Audit: {notes}",
    )
    if not result.get("ok"):
        return {"success": False, "error": result.get("error", "audit failed")}

    delta = int(result["delta"])
    if delta == 0:
        return {
            "success": True,
            "product_name": product.name,
            "barcode": product.barcode,
            "discrepancy": 0,
            "note": "Counted quantity matches the system — nothing to adjust.",
        }

    _log_ledger(
        company_id,
        {
            "action": "audit_inventory",
            "barcode": product.barcode,
            "product_name": product.name,
            "old_stock": result["old_stock"],
            "actual_stock": actual_stock,
            "discrepancy": delta,
            "notes": notes,
        },
    )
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
    if client is None or os.environ.get("OFFLINE_MODE") == "1":
        from inventory_db import db_instance

        res = db_instance.transfer_stock(
            product.barcode, from_location, to_location, qty, company_id=company_id
        )
        fact_store.bump(company_id)
        return res

    from firebase_admin import firestore

    company_ref = _company_ref(client, company_id)
    ref = company_ref.collection("products").document(product.id)
    tx_ref = company_ref.collection("transactions").document()

    @firestore.transactional
    def _txn(transaction):
        snapshot = ref.get(transaction=transaction)
        if not snapshot.exists:
            return {"ok": False, "error": "product no longer exists"}
        data = snapshot.to_dict() or {}
        loc_map = {
            str(k): int(v or 0)
            for k, v in (data.get("locationQuantities") or {}).items()
        }
        held_map = {
            str(k): int(v or 0)
            for k, v in (data.get("heldLocationQuantities") or {}).items()
        }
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

    result = _txn(client.transaction())
    if not result.get("ok"):
        return {"success": False, "error": result.get("error", "transfer failed")}
    _log_ledger(
        company_id,
        {
            "action": "transfer_stock",
            "barcode": product.barcode,
            "product_name": product.name,
            "from_location": from_location,
            "to_location": to_location,
            "qty": qty,
        },
    )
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
    if client is None or os.environ.get("OFFLINE_MODE") == "1":
        from inventory_db import db_instance

        res = db_instance.set_min_threshold(
            product.barcode, new_threshold, company_id=company_id
        )
        fact_store.bump(company_id)
        return res

    try:
        _company_ref(client, company_id).collection("products").document(product.id).set(
            {
                "lowStockThreshold": new_threshold,
                "updatedAt": datetime.now(timezone.utc),
            },
            merge=True,
        )
    except Exception as exc:
        return {"success": False, "error": str(exc)}

    _log_ledger(
        company_id,
        {
            "action": "set_min_threshold",
            "barcode": product.barcode,
            "product_name": product.name,
            "old_threshold": product.min_threshold,
            "new_threshold": new_threshold,
        },
    )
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

# What the app needs before a product is usable on its screens. Anything absent
# here is asked for rather than invented: a guessed price or shelf is worse than
# a question, because it looks authoritative and quietly corrupts reporting.
REQUIRED_PRODUCT_FIELDS = ("name", "quantity", "location")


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
    quantity = max(0, int(quantity))
    location = (location or "").strip()

    client = _client()
    if client is None or os.environ.get("OFFLINE_MODE") == "1":
        from inventory_db import db_instance

        record = {
            "barcode": barcode or name,
            "name": name,
            "stock": quantity,
            "min_threshold": low_stock_threshold,
            "category": category_name or "General",
            "cost_price": cost_price,
            "selling_price": selling_price,
            "location": location,
        }
        db_instance.upsert_product(record, company_id=company_id)
        fact_store.bump(company_id)
        return {"success": True, "product_name": name, "barcode": record["barcode"],
                "product_id": record["barcode"],
                "quantity": quantity, "location": location, "offline": True}

    blocked = _limit_error(client, company_id, plan_limits.PRODUCTS)
    if blocked:
        return blocked

    # A new product follows the workspace's unit conversion for its category,
    # brand and sub-category, as one made in the app does. Read here rather
    # than from the fact snapshot, which does not carry settings.
    try:
        company = _company_ref(client, company_id).get().to_dict() or {}
        rules = units.rules_from_settings(
            (company.get("settings") or {}).get("unitConversions")
        )
    except Exception:
        rules = []  # a product without its pack beats no product at all
    unit_fields = units.units_for_new_product(
        rules, unit, category_id=category_id, company=brand, size=size
    )

    now = datetime.now(timezone.utc)
    doc = _company_ref(client, company_id).collection("products").document()
    payload = {
        "name": name,
        "barcode": barcode or "",
        "quantity": quantity,
        "heldQuantity": 0,
        "locationQuantities": {location: quantity} if location else {},
        "heldLocationQuantities": {},
        "lowStockThreshold": max(0, int(low_stock_threshold)),
        "categoryId": category_id or "",
        "categoryName": category_name or "",
        "costPrice": float(cost_price or 0.0),
        "sellingPrice": float(selling_price or 0.0),
        "company": brand or "",
        "size": size or "",
        "description": description or "",
        **unit_fields,
        "preferredVendorId": "",
        "preferredVendorName": vendor_name or "",
        "lastVendorId": "",
        "lastVendorName": "",
        "vendorPrices": {},
        "createdAt": now,
        "updatedAt": now,
        "createdBy": AI_ACTOR_ID,
        "createdByName": AI_ACTOR_NAME,
        "updatedBy": AI_ACTOR_ID,
        "updatedByName": AI_ACTOR_NAME,
    }
    try:
        batch = client.batch()
        batch.set(doc, payload)
        if quantity > 0:
            created = ProductFact(
                id=doc.id, barcode=payload["barcode"] or doc.id, name=name,
                quantity=quantity, location=location,
            )
            tx_ref = _company_ref(client, company_id).collection("transactions").document()
            batch.set(
                tx_ref,
                _transaction_payload(
                    created, "stock_in", quantity,
                    "Opening stock (created via Ask AI)", now, location=location,
                    vendor_name=vendor_name,
                    unit_cost=float(cost_price or 0.0) or None,
                ),
            )
        batch.commit()
    except Exception as exc:
        return {"success": False, "error": f"could not create the product: {exc}"}

    _record_usage(client, company_id, plan_limits.PRODUCTS)

    _log_ledger(
        company_id,
        {
            "action": "create_product",
            "product_id": doc.id,
            "barcode": payload["barcode"],
            "product_name": name,
            "quantity": quantity,
            "location": location,
            "category": category_name,
        },
    )
    fact_store.bump(company_id)
    return {
        "success": True,
        "product_id": doc.id,
        "product_name": name,
        "barcode": payload["barcode"],
        "quantity": quantity,
        "location": location,
        "category": category_name,
    }


def _create_counted_document(
    company_id: str,
    key: str,
    payload: Dict[str, Any],
    doc_id: str = "",
) -> Dict[str, Any]:
    """Create one document in a plan-capped collection.

    Used for invoices and sales orders so those creates cannot skip the same
    cap that products and purchase orders already go through. Admin SDK writes
    never see firestore.rules, so the check has to live here.
    """
    collection = plan_limits.COUNTED_COLLECTIONS[key]
    client = _client()
    if client is None or os.environ.get("OFFLINE_MODE") == "1":
        return {
            "success": False,
            "error": f"cannot create {collection} without Firestore",
        }

    blocked = _limit_error(client, company_id, key)
    if blocked:
        return blocked

    col = _company_ref(client, company_id).collection(collection)
    ref = col.document(doc_id) if doc_id else col.document()
    body = dict(payload or {})
    body.setdefault("createdBy", AI_ACTOR_ID)
    body.setdefault("createdByName", AI_ACTOR_NAME)
    body.setdefault("createdAt", datetime.now(timezone.utc))
    try:
        ref.set(body)
    except Exception as exc:
        return {"success": False, "error": f"could not save {collection}: {exc}"}

    _record_usage(client, company_id, key)
    fact_store.bump(company_id)
    return {"success": True, "id": ref.id, "collection": collection}


def create_invoice(
    company_id: str, payload: Optional[Dict[str, Any]] = None, invoice_id: str = ""
) -> Dict[str, Any]:
    """Create an invoice after enforcing the workspace invoice cap."""
    return _create_counted_document(
        company_id, plan_limits.INVOICES, payload or {}, invoice_id
    )


def create_sales_order(
    company_id: str, payload: Optional[Dict[str, Any]] = None, order_id: str = ""
) -> Dict[str, Any]:
    """Create a sales order after enforcing the workspace sales-order cap."""
    return _create_counted_document(
        company_id, plan_limits.SALES_ORDERS, payload or {}, order_id
    )
