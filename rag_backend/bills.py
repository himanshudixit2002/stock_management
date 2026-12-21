"""Supplier bill scan (read-only) and confirmed commit (writes).

`/scan` extracts and matches. It never writes. `/commit` is the only path that
touches stock, and only after the shopkeeper has confirmed every line.
"""

from __future__ import annotations

from typing import Any, Dict, List, Optional

import bill_ocr
import writes
from facts import ProductFact, fact_store
from resolver import ProductResolver

LOW_CONFIDENCE = bill_ocr.LOW_CONFIDENCE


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


def _qty_int(qty: Any) -> int:
    try:
        n = int(round(float(qty)))
    except (TypeError, ValueError):
        n = 0
    return n


def resolve_line(item: Dict[str, Any], resolver: ProductResolver, index: int) -> Dict[str, Any]:
    raw_name = str(item.get("raw_name") or "").strip()
    qty = float(item.get("qty") or 0)
    qty_i = _qty_int(qty)
    unit = str(item.get("unit") or "pcs")
    buy_rate = float(item.get("buy_rate") or 0)
    confidence = float(item.get("confidence") or 0)
    qty_conf = float(item.get("qty_confidence") or confidence)
    rate_conf = float(item.get("rate_confidence") or confidence)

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


def commit_bill(
    company_id: str,
    payload: Dict[str, Any],
    *,
    can_add_products: bool = True,
) -> Dict[str, Any]:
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

    planned: List[Dict[str, Any]] = []
    for raw in incoming:
        if not isinstance(raw, dict):
            continue
        if raw.get("checked") is False:
            continue
        status = str(raw.get("status") or "")
        create_new = bool(raw.get("create_new"))
        qty = _qty_int(raw.get("qty"))
        if qty <= 0:
            return {
                "success": False,
                "error": "invalid_qty",
                "message": f"Quantity for {raw.get('name') or raw.get('raw_name') or 'a line'} must be at least 1.",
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
                    "buy_rate": float(raw.get("buy_rate") or 0),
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
                "buy_rate": float(raw.get("buy_rate") or 0),
                "location": str(raw.get("location") or _default_location(facts, product)),
            }
        )

    if not planned:
        return {"success": False, "error": "no_lines", "message": "Nothing to add."}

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
                return {
                    "success": False,
                    "error": "write_failed",
                    "message": outcome.get("error") or "Could not create a new item.",
                    "results": results,
                    "added": added,
                }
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
            facts = fact_store.get(company_id, force=True)
            continue

        product = step["product"]
        outcome = writes.update_stock(
            product,
            step["qty"],
            reason=reason,
            company_id=company_id,
            location=step["location"] or None,
            unit_cost=step["buy_rate"] if step["buy_rate"] > 0 else None,
            vendor_name=supplier,
        )
        if not outcome.get("success"):
            return {
                "success": False,
                "error": "write_failed",
                "message": outcome.get("error") or "Could not add stock.",
                "results": results,
                "added": added,
            }
        if step["buy_rate"] > 0:
            writes.update_cost_price(
                product,
                step["buy_rate"],
                company_id=company_id,
                unit_cost=step["buy_rate"],
            )
        added += 1
        results.append(
            {
                "kind": "stock_in",
                "product_id": product.id,
                "product_name": product.name,
                "barcode": product.barcode,
                "old_stock": outcome.get("old_stock"),
                "new_stock": outcome.get("new_stock"),
                "quantity": step["qty"],
                "buy_rate": step["buy_rate"],
                "cost_price": step["buy_rate"] if step["buy_rate"] > 0 else product.cost_price,
            }
        )
        facts = fact_store.get(company_id, force=True)
        refreshed = facts.by_id(product.id)
        if refreshed is not None:
            step["product"] = refreshed

    return {
        "success": True,
        "added": added,
        "supplier_name": supplier,
        "bill_number": bill_number,
        "results": results,
        "message": f"{added} items added to stock",
    }
