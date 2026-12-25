"""A made-up shop for a test, in one line.

``OFFLINE_MODE=1`` keeps the database and Google out of reach. Products may be
written the short way (stock, min_threshold, cost_price) or as the database has
them; what is kept is always the database's own shape.
"""

from __future__ import annotations

import os
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional

os.environ["OFFLINE_MODE"] = "1"

TEST_COMPANY = "test_company"

DEFAULT_PRODUCTS = [
    {"id": "p_apples", "barcode": "89010001", "name": "Fresh Apples (kg)", "stock": 15, "min_threshold": 50,
     "category": "Produce", "cost_price": 1.20, "selling_price": 2.50},
    {"id": "p_laptops", "barcode": "89010002", "name": "Pro Laptops 15-inch", "stock": 100, "min_threshold": 20,
     "category": "Electronics", "cost_price": 650.00, "selling_price": 999.00},
    {"id": "p_water", "barcode": "89010003", "name": "Sparkling Water Pack of 12", "stock": 200, "min_threshold": 100,
     "category": "Beverages", "cost_price": 4.00, "selling_price": 8.99},
    {"id": "p_milk", "barcode": "89010004", "name": "Organic Whole Milk 1L", "stock": 8, "min_threshold": 30,
     "category": "Dairy", "cost_price": 1.50, "selling_price": 2.99},
]

_SHORT = {
    "stock": "quantity", "min_threshold": "lowStockThreshold", "category": "categoryName", "cost_price": "costPrice",
    "selling_price": "sellingPrice", "held_quantity": "heldQuantity", "location_quantities": "locationQuantities",
    "vendor_id": "preferredVendorId", "vendor_name": "preferredVendorName", "pack_unit": "packUnit",
    "units_per_pack": "unitsPerPack", "brand": "company",
}


def ago(days: float, hour: Optional[int] = None) -> str:
    """A moment [days] ago, as the database would give it."""
    when = datetime.now(timezone.utc) - timedelta(days=days)
    return (when.replace(hour=hour, minute=0) if hour is not None else when).isoformat()


def document(product: Dict[str, Any]) -> Dict[str, Any]:
    """[product] as the database has it."""
    doc = {_SHORT.get(k, k): v for k, v in product.items() if k != "location"}
    if not doc.get("locationQuantities"):
        place = product.get("location") or ("" if "quantity" in product else "Shop")
        doc["locationQuantities"] = {place: doc.get("quantity", 0)} if place else {}
    doc.setdefault("createdAt", ago(200))
    return doc


def headers(company_id: str = TEST_COMPANY) -> dict:
    return {"x-company-id": company_id}


def seed(
    products: Optional[List[Dict[str, Any]]] = None,
    company_id: str = TEST_COMPANY,
    batches=None, invoices=None, customers=None, transactions=None, vendors=None, purchase_orders=None, categories=None,
    company: Optional[Dict[str, Any]] = None,
):
    """Replace a shop with this one and return its facts."""
    import local_shop
    from facts import fact_store

    docs = [document(p) for p in (DEFAULT_PRODUCTS if products is None else products)]
    named = {p["preferredVendorId"]: p.get("preferredVendorName", "") for p in docs if p.get("preferredVendorId")}
    local_shop.put(
        company_id, products=docs, batches=list(batches or []), invoices=list(invoices or []),
        customers=list(customers or []), transactions=list(transactions or []),
        vendors=list(vendors or [{"id": k, "name": v} for k, v in named.items()]),
        purchaseOrders=list(purchase_orders or []),
        categories=list(categories or [{"id": f"c_{n}", "name": n} for n in sorted({p.get("categoryName", "") for p in docs} - {""})]),
        company=dict(company or {}),
    )
    fact_store.bump(company_id)
    return fact_store.get(company_id, force=True)


def product(company_id: str = TEST_COMPANY, barcode: str = "89010001"):
    from facts import fact_store

    return fact_store.get(company_id).by_barcode(barcode)
