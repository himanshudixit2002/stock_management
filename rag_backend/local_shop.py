"""Made-up shops, held in memory, for tests and for trying things out.

They hold documents exactly as the database does, so what is tested is what runs.
Nothing here is reachable on a server: ``db.client`` is used there.
"""

from __future__ import annotations

import copy
from typing import Any, Dict, List

COLLECTIONS = (
    "products", "transactions", "invoices", "customers", "vendors", "categories", "batches", "purchaseOrders",
)

_shops: Dict[str, Dict[str, Any]] = {}


def shop(company_id: str) -> Dict[str, Any]:
    """[company_id]'s documents: {collection: [document with its id]}, and "company"."""
    found = _shops.setdefault(company_id, {})
    for name in COLLECTIONS:
        found.setdefault(name, [])
    found.setdefault("company", {})
    return found


def put(company_id: str, **collections: Any) -> None:
    """Replace whole collections of a shop."""
    here = shop(company_id)
    for name, rows in collections.items():
        here[name] = copy.deepcopy(rows)


def rows(company_id: str, collection: str) -> List[Dict[str, Any]]:
    return shop(company_id)[collection]


def product(company_id: str, product_id: str) -> Dict[str, Any] | None:
    return next((p for p in rows(company_id, "products") if p.get("id") == product_id), None)


def forget(company_id: str) -> None:
    _shops.pop(company_id, None)
