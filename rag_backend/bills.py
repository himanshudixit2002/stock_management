"""Supplier bill scan (read-only) and confirmed commit (writes).

`/scan` extracts and matches. It never writes. `/commit` is the only path that
touches stock, and only after the shopkeeper has confirmed every line.
"""

from __future__ import annotations

from typing import Any, Dict, List, Optional

import dataclasses
import math
import os
import re
import threading
from datetime import datetime, timezone
from typing import Tuple

import bill_ocr
import writes
from facts import ProductFact, fact_store
from resolver import ProductResolver

LOW_CONFIDENCE = bill_ocr.LOW_CONFIDENCE
MAX_BILL_LINES = 500
MAX_BILL_QTY = 1_000_000
_IDEMPOTENCY_KEY_RE = re.compile(r"^[A-Za-z0-9_-]{8,128}$")
_offline_commits_lock = threading.Lock()
_offline_commits: Dict[Tuple[str, str], Dict[str, Any]] = {}


def _candidate(product: ProductFact, score: float = 1.0) -> Dict[str, Any]:
    return {
        "product_id": product.id,
        "barcode": product.barcode,
        "name": product.name,
        "current_stock": int(product.quantity),
        "unit": product.unit or "pcs",
        "cost_price": float(product.cost_price or 0.0),
        "score": round(float(score), 4),
        "location": product.location or "",
    }


def _safe_float(value: Any, default: float = 0.0) -> float:
    if value is None or isinstance(value, bool):
        return default
    try:
        n = float(value)
    except (TypeError, ValueError, OverflowError):
        return default
    return n if math.isfinite(n) else default


def _qty_int(qty: Any) -> int:
    if qty is None or isinstance(qty, bool):
        return 0
    try:
        f = float(qty)
    except (TypeError, ValueError, OverflowError):
        return 0
    if not math.isfinite(f):
        return 0
    return int(round(f))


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


def resolve_line(item: Dict[str, Any], resolver: ProductResolver, index: int) -> Dict[str, Any]:
    raw_name = str(item.get("raw_name") or "").strip()
    qty = _safe_float(item.get("qty"), 0.0)
    qty_i = _qty_int(qty)
    unit = str(item.get("unit") or "pcs")
    buy_rate = max(0.0, _safe_float(item.get("buy_rate"), 0.0))
    confidence = _safe_float(item.get("confidence"), 0.0)
    qty_conf = _safe_float(item.get("qty_confidence"), confidence)
    rate_conf = _safe_float(item.get("rate_confidence"), confidence)

    resolution = resolver.resolve(raw_name)
    line: Dict[str, Any] = {
        "line_id": f"line-{index + 1}",
        "raw_name": raw_name,
        "qty": qty,
        "unit": unit,
        "buy_rate": buy_rate,
        "confidence": confidence,
        "qty_confidence": qty_conf,
        "rate_confidence": rate_conf,
        "low_confidence_qty": qty_conf < LOW_CONFIDENCE or qty_i <= 0,
        "low_confidence_rate": rate_conf < LOW_CONFIDENCE,
        "status": "unmatched",
        "matched_product": None,
        "candidates": [],
        "new_item": {
            "name": raw_name,
            "qty": qty,
            "unit": unit,
            "buy_rate": buy_rate,
        },
        "before_stock": None,
        "after_stock": None,
        "checked": True,
    }

    if resolution.status == "resolved" and resolution.product is not None:
        product = resolution.product
        before = int(product.quantity)
        after = before + max(0, qty_i)
        line.update(
            {
                "status": "matched",
                "matched_product": _candidate(product, resolution.candidates[0].score),
                "candidates": [_candidate(c.product, c.score) for c in resolution.candidates[:3]],
                "before_stock": before,
                "after_stock": after,
                "new_item": None,
            }
        )
        return line

    if resolution.status == "ambiguous":
        line.update(
            {
                "status": "ambiguous",
                "candidates": [
                    _candidate(c.product, c.score) for c in resolution.candidates[:3]
                ],
                "new_item": {
                    "name": raw_name,
                    "qty": qty,
                    "unit": unit,
                    "buy_rate": buy_rate,
                },
            }
        )
        return line

    return line


def scan_bill(
    company_id: str,
    data: bytes,
    mime: str = "",
    filename: str = "",
) -> Dict[str, Any]:
    extracted = bill_ocr.extract_bill(data, mime, filename)
    facts = fact_store.get(company_id, force=True)
    resolver = ProductResolver(facts.products)
    lines = [
        resolve_line(item, resolver, i)
        for i, item in enumerate(extracted["line_items"])
    ]
    return {
        "supplier_name": extracted["supplier_name"],
        "bill_number": extracted["bill_number"],
        "bill_date": extracted["bill_date"],
        "total_amount": extracted["total_amount"],
        "line_count": len(lines),
        "lines": lines,
        "mime_type": bill_ocr.sniff_mime(data, mime, filename),
        "wrote": False,
    }


def _default_location(facts: Any, product: Optional[ProductFact] = None) -> str:
    if product and product.location:
        return product.location
    locations = list(getattr(facts, "configured_locations", None) or [])
    if locations:
        return locations[0]
    if product and product.location_quantities:
        return next(iter(product.location_quantities))
    return ""


def _firestore_client():
    if os.environ.get("OFFLINE_MODE") == "1":
        return None
    return writes._client()


def _claim_idempotency(client, company_id: str, key: str, supplier: str, bill_number: str) -> Tuple[str, Optional[Dict[str, Any]]]:
    if client is None:
        with _offline_commits_lock:
            existing = _offline_commits.get((company_id, key))
            if existing is not None:
                return existing.get("status", "in_progress"), existing
            _offline_commits[(company_id, key)] = {"status": "in_progress"}
            return "claimed", None

    from firebase_admin import firestore

    ref = (
        client.collection("companies")
        .document(company_id)
        .collection("bill_commits")
        .document(key)
    )

    @firestore.transactional
    def _txn(transaction):
        snap = ref.get(transaction=transaction)
        if snap.exists:
            data = snap.to_dict() or {}
            return str(data.get("status") or "in_progress"), data
        transaction.set(
            ref,
            {
                "status": "in_progress",
                "supplier_name": supplier,
                "bill_number": bill_number,
                "created_at": datetime.now(timezone.utc),
            },
        )
        return "claimed", None

    return _txn(client.transaction())


def _finish_idempotency(client, company_id: str, key: Optional[str], status: str, payload: Dict[str, Any]) -> None:
    if not key:
        return
    if client is None:
        with _offline_commits_lock:
            _offline_commits[(company_id, key)] = {"status": status, **payload}
        return
    ref = (
        client.collection("companies")
        .document(company_id)
        .collection("bill_commits")
        .document(key)
    )
    try:
        ref.set(
            {
                "status": status,
                "updated_at": datetime.now(timezone.utc),
                **payload,
            },
            merge=True,
        )
    except Exception as exc:
        print(f"[bills] could not persist bill_commits/{key}: {exc}")


def _commit_stock_in_atomic(
    client,
    company_id: str,
    planned: List[Dict[str, Any]],
    reason: str,
    supplier: str,
    bill_number: str,
    *,
    can_edit_products: bool,
    idempotency_key: Optional[str],
) -> Dict[str, Any]:
    """Commit an all-stock-in bill in one Firestore transaction."""
    from firebase_admin import firestore

    company_ref = client.collection("companies").document(company_id)
    commit_ref = (
        company_ref.collection("bill_commits").document(idempotency_key)
        if idempotency_key
        else None
    )

    @firestore.transactional
    def _txn(transaction):
        company_snap = company_ref.get(transaction=transaction)
        if company_snap is not None and getattr(company_snap, "exists", False):
            if not writes._is_active_company(company_snap.to_dict() or {}):
                return {
                    "success": False,
                    "error": "company_inactive",
                    "message": "This workspace is not active.",
                    "status_code": 403,
                }
        # Firestore requires all reads before any writes.
        snaps: Dict[str, Dict[str, Any]] = {}
        for step in planned:
            pid = step["product"].id
            if pid not in snaps:
                snap = company_ref.collection("products").document(pid).get(transaction=transaction)
                if not snap.exists:
                    return {
                        "success": False,
                        "error": "unknown_product",
                        "message": f"{step['product'].name} no longer exists.",
                    }
                snaps[pid] = snap.to_dict() or {}

        now = datetime.now(timezone.utc)
        results: List[Dict[str, Any]] = []
        pending_product_updates: Dict[str, Dict[str, Any]] = {}
        tx_writes: List[Tuple[Any, Dict[str, Any]]] = []

        for step in planned:
            product = step["product"]
            pid = product.id
            data = snaps[pid]
            old = int(data.get("quantity", 0) or 0)
            loc_map = {
                str(k): int(v or 0) for k, v in (data.get("locationQuantities") or {}).items()
            }
            held_map = {
                str(k): int(v or 0) for k, v in (data.get("heldLocationQuantities") or {}).items()
            }
            if loc_map and sum(loc_map.values()) != old:
                return {
                    "success": False,
                    "error": "write_failed",
                    "message": f"{product.name} totals disagree with its locations. Fix that first.",
                }
            loc = (step["location"] or "").strip()
            updated_locs, problem = writes._plan_location_changes(loc_map, held_map, step["qty"], loc or None)
            if problem:
                return {"success": False, "error": "write_failed", "message": problem}
            new = old + step["qty"]
            if updated_locs and sum(updated_locs.values()) != new:
                return {
                    "success": False,
                    "error": "write_failed",
                    "message": "Internal check failed: locations would not match the total.",
                }

            buy_rate = step["buy_rate"]
            live_cost = data.get("costPrice")
            new_cost = buy_rate if (can_edit_products and buy_rate > 0) else (writes._valid_cost(live_cost) or 0.0)
            data["quantity"] = new
            if updated_locs:
                data["locationQuantities"] = updated_locs
            if can_edit_products and buy_rate > 0:
                data["costPrice"] = buy_rate

            update_doc = pending_product_updates.setdefault(pid, {})
            update_doc.update(
                {
                    "quantity": new,
                    "updatedAt": now,
                    "updatedBy": writes.AI_ACTOR_ID,
                    "updatedByName": writes.AI_ACTOR_NAME,
                }
            )
            if updated_locs:
                update_doc["locationQuantities"] = updated_locs
            if can_edit_products and buy_rate > 0:
                update_doc["costPrice"] = buy_rate
            if supplier:
                update_doc["lastVendorName"] = supplier

            tx_ref = company_ref.collection("transactions").document()
            tx_writes.append(
                (
                    tx_ref,
                    writes._transaction_payload(
                        product,
                        "stock_in",
                        step["qty"],
                        reason,
                        now,
                        location=loc or product.location,
                        vendor_name=supplier,
                        unit_cost=buy_rate if buy_rate > 0 else None,
                        cost_price=live_cost,
                        cost_price_provided=True,
                    ),
                )
            )
            results.append(
                {
                    "kind": "stock_in",
                    "product_id": pid,
                    "product_name": product.name,
                    "barcode": product.barcode,
                    "old_stock": old,
                    "new_stock": new,
                    "quantity": step["qty"],
                    "buy_rate": buy_rate,
                    "cost_price": new_cost,
                }
            )

        for pid, patch in pending_product_updates.items():
            transaction.update(company_ref.collection("products").document(pid), patch)
        for tx_ref, tx_body in tx_writes:
            transaction.set(tx_ref, tx_body)

        response = {
            "success": True,
            "added": len(results),
            "supplier_name": supplier,
            "bill_number": bill_number,
            "results": results,
            "message": f"{len(results)} items added to stock",
        }
        if commit_ref is not None:
            transaction.set(
                commit_ref,
                {
                    "status": "completed",
                    "updated_at": now,
                    "response": response,
                    "results": results,
                    "added": len(results),
                },
                merge=True,
            )
        return response

    return _txn(client.transaction())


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

    facts = fact_store.get(company_id, force=True)
    supplier = str(payload.get("supplier_name") or "").strip()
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
                }
            )
            continue

        product_id = str(raw.get("product_id") or "").strip()
        product = facts.by_id(product_id) if product_id else None
        if product is None and raw.get("barcode"):
            product = facts.by_barcode(str(raw.get("barcode")))
        if product is None:
            return {
                "success": False,
                "error": "unknown_product",
                "message": "One of the selected items is not in this shop.",
            }
        planned.append(
            {
                "kind": "stock_in",
                "product": product,
                "qty": qty,
                "buy_rate": buy_rate,
                "location": str(raw.get("location") or _default_location(facts, product)),
            }
        )

    if not planned:
        return {"success": False, "error": "no_lines", "message": "Nothing to add."}

    client = _firestore_client()
    if idempotency_key:
        claim_status, existing = _claim_idempotency(
            client, company_id, idempotency_key, supplier, bill_number
        )
        if claim_status == "completed" and existing and isinstance(existing.get("response"), dict):
            return existing["response"]
        if claim_status == "in_progress":
            return {
                "success": False,
                "error": "duplicate_in_flight",
                "message": "This bill commit is already in progress.",
                "status_code": 409,
            }
        if claim_status != "claimed":
            return {
                "success": False,
                "error": "previous_attempt_failed",
                "message": "An earlier attempt for this bill partially applied; review results before retrying.",
                "results": (existing or {}).get("results") or [],
                "added": int((existing or {}).get("added") or 0),
                "status_code": 409,
            }

    if client is not None and all(step["kind"] == "stock_in" for step in planned):
        try:
            outcome = _commit_stock_in_atomic(
                client,
                company_id,
                planned,
                reason,
                supplier,
                bill_number,
                can_edit_products=can_edit_products,
                idempotency_key=idempotency_key,
            )
        except Exception as exc:
            outcome = {
                "success": False,
                "error": "write_failed",
                "message": f"Could not commit bill atomically: {exc}",
            }
        if not outcome.get("success") and idempotency_key:
            _finish_idempotency(client, company_id, idempotency_key, "failed", outcome)
        fact_store.bump(company_id)
        return outcome

    local_products: Dict[str, ProductFact] = {p.id: p for p in facts.products if p.id}
    results: List[Dict[str, Any]] = []
    added = 0
    for step in planned:
        if step["kind"] == "create":
            outcome = writes.create_product(
                company_id,
                name=step["name"],
                quantity=step["qty"],
                location=step["location"],
                cost_price=step["buy_rate"],
                unit=step["unit"],
                vendor_name=supplier,
            )
            if not outcome.get("success"):
                failure = {
                    "success": False,
                    "error": "write_failed",
                    "message": outcome.get("error") or "Could not create a new item.",
                    "results": results,
                    "added": added,
                }
                _finish_idempotency(client, company_id, idempotency_key, "failed", failure)
                fact_store.bump(company_id)
                return failure
            added += 1
            results.append(
                {
                    "kind": "create",
                    "product_name": outcome.get("product_name"),
                    "product_id": outcome.get("product_id"),
                    "quantity": step["qty"],
                    "buy_rate": step["buy_rate"],
                    "cost_price": step["buy_rate"],
                }
            )
            _finish_idempotency(
                client, company_id, idempotency_key, "in_progress",
                {"results": results, "added": added},
            )
            continue

        product = local_products.get(step["product"].id, step["product"])
        apply_cost = step["buy_rate"] > 0 and can_edit_products
        outcome = writes.update_stock(
            product,
            step["qty"],
            reason=reason,
            company_id=company_id,
            location=step["location"] or None,
            unit_cost=step["buy_rate"] if step["buy_rate"] > 0 else None,
            update_product_cost=apply_cost,
            vendor_name=supplier,
        )
        if not outcome.get("success"):
            failure = {
                "success": False,
                "error": "write_failed",
                "message": outcome.get("error") or "Could not add stock.",
                "results": results,
                "added": added,
            }
            _finish_idempotency(client, company_id, idempotency_key, "failed", failure)
            fact_store.bump(company_id)
            return failure
        new_cost = step["buy_rate"] if apply_cost else product.cost_price
        new_stock = outcome.get("new_stock", product.quantity + step["qty"])
        if product.id:
            local_products[product.id] = dataclasses.replace(
                product, quantity=int(new_stock), cost_price=new_cost
            )
        added += 1
        results.append(
            {
                "kind": "stock_in",
                "product_id": product.id,
                "product_name": product.name,
                "barcode": product.barcode,
                "old_stock": outcome.get("old_stock"),
                "new_stock": new_stock,
                "quantity": step["qty"],
                "buy_rate": step["buy_rate"],
                "cost_price": new_cost,
            }
        )
        _finish_idempotency(
            client, company_id, idempotency_key, "in_progress",
            {"results": results, "added": added},
        )

    fact_store.bump(company_id)
    response = {
        "success": True,
        "added": added,
        "supplier_name": supplier,
        "bill_number": bill_number,
        "results": results,
        "message": f"{added} items added to stock",
    }
    _finish_idempotency(
        client, company_id, idempotency_key, "completed",
        {"response": response, "results": results, "added": added},
    )
    return response
