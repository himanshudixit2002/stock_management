"""Plan caps on the Admin SDK write path.

Nova writes skip firestore.rules, so these asserts are the ones that keep a
Starter workspace from growing past its catalog, invoice, and order caps.
"""

from __future__ import annotations

import os
from typing import Any, Dict, Iterable, List, Optional

import pytest

# These tests exercise the online write path with a fake client. OFFLINE_MODE
# would skip Firestore entirely and make every cap assertion a tautology.
os.environ.pop("OFFLINE_MODE", None)

import plan_limits
import writes
from facts import ProductFact


class _Snap:
    def __init__(self, data: Optional[Dict[str, Any]], doc_id: str = ""):
        self._data = None if data is None else dict(data)
        self.id = doc_id
        self.exists = data is not None

    def to_dict(self):
        return None if self._data is None else dict(self._data)

    def get(self):
        return self


class _CountResult:
    def __init__(self, value: int):
        self.value = value


class _CountQuery:
    def __init__(self, n: int):
        self._n = n

    def get(self):
        return [[_CountResult(self._n)]]


class _DocRef:
    def __init__(self, store: "FakeFirestore", path: str):
        self._store = store
        self.path = path
        self.id = path.rsplit("/", 1)[-1]

    def get(self, transaction=None):
        return _Snap(self._store.docs.get(self.path), self.id)

    def _apply_patch(self, data, merge=False):
        current = dict(self._store.docs.get(self.path) or {}) if merge else {}
        if merge:
            for key, value in dict(data).items():
                if "." in key:
                    parts = key.split(".")
                    target = current
                    for part in parts[:-1]:
                        if not isinstance(target.get(part), dict):
                            target[part] = {}
                        else:
                            target[part] = dict(target[part])
                        target = target[part]
                    leaf = parts[-1]
                    inc = getattr(value, "value", None)
                    if type(value).__name__ == "Increment" and inc is not None:
                        target[leaf] = (target.get(leaf) or 0) + inc
                    else:
                        target[leaf] = value
                elif isinstance(value, dict) and isinstance(current.get(key), dict):
                    nested = dict(current[key])
                    nested.update(value)
                    current[key] = nested
                else:
                    current[key] = value
            self._store.docs[self.path] = current
        else:
            self._store.docs[self.path] = dict(data)

    def set(self, data, merge=False):
        self._apply_patch(data, merge=merge)

    def collection(self, name: str) -> "_ColRef":
        return _ColRef(self._store, f"{self.path}/{name}")

    def update(self, data):
        if self.path not in self._store.docs:
            raise KeyError(f"Document not found: {self.path}")
        self._apply_patch(data, merge=True)


class _ColRef:
    def __init__(self, store: "FakeFirestore", path: str):
        self._store = store
        self.path = path

    def document(self, doc_id: Optional[str] = None) -> _DocRef:
        if not doc_id:
            self._store.auto += 1
            doc_id = f"auto{self._store.auto}"
        return _DocRef(self._store, f"{self.path}/{doc_id}")

    def count(self):
        return _CountQuery(len(self._docs()))

    def stream(self) -> Iterable[_Snap]:
        for path, data in self._docs():
            yield _Snap(data, path.rsplit("/", 1)[-1])

    def _docs(self):
        prefix = self.path + "/"
        out = []
        for path, data in self._store.docs.items():
            rest = path[len(prefix) :] if path.startswith(prefix) else None
            if rest is not None and "/" not in rest:
                out.append((path, data))
        return out


class _Batch:
    def __init__(self, store: "FakeFirestore"):
        self._store = store
        self._ops: List[tuple] = []

    def set(self, ref: _DocRef, data, merge=False):
        self._ops.append((ref, data, merge))

    def commit(self):
        for ref, data, merge in self._ops:
            ref.set(data, merge=merge)
        self._ops.clear()


class _Transaction:
    def __init__(self, store: "FakeFirestore"):
        self._store = store
        self._in_progress = False
        self._max_attempts = 1
        self._read_only = False
        self._id = b"fake-txn"
        self._ops: List[tuple] = []

    def _begin(self, retry_id=None):
        self._in_progress = True
        self._ops = []

    def _clean_up(self):
        self._in_progress = False
        self._ops = []

    def _rollback(self):
        self._in_progress = False
        self._ops = []

    def _commit(self):
        for kind, ref, data, merge in self._ops:
            if kind == "set":
                ref.set(data, merge=merge)
            elif kind == "update":
                ref.update(data)
            elif kind == "delete":
                self._store.docs.pop(ref.path, None)
        self._in_progress = False
        self._ops = []

    def set(self, ref: _DocRef, data, merge=False):
        self._ops.append(("set", ref, data, merge))

    def update(self, ref: _DocRef, data):
        self._ops.append(("update", ref, data, True))

    def delete(self, ref: _DocRef):
        self._ops.append(("delete", ref, None, False))


class FakeFirestore:
    def __init__(self):
        self.docs: Dict[str, Dict[str, Any]] = {}
        self.auto = 0

    def collection(self, name: str) -> _ColRef:
        return _ColRef(self, name)

    def batch(self) -> _Batch:
        return _Batch(self)

    def transaction(self) -> _Transaction:
        return _Transaction(self)


COMPANY = "co_limits"


def _seed(plan_id: str = "starter", counts: Optional[Dict[str, int]] = None, **extra):
    db = FakeFirestore()
    company = {"companyName": "Limit Shop", "plan": {"planId": plan_id, "status": "active"}}
    if counts is not None:
        company["counts"] = dict(counts)
    company.update(extra)
    db.docs[f"companies/{COMPANY}"] = company
    return db


def _add_docs(db: FakeFirestore, collection: str, n: int):
    for i in range(n):
        db.docs[f"companies/{COMPANY}/{collection}/d{i}"] = {"name": f"{collection}-{i}"}


@pytest.fixture
def db(monkeypatch):
    store = _seed()
    monkeypatch.setattr(writes, "_client", lambda: store)
    monkeypatch.delenv("OFFLINE_MODE", raising=False)
    return store


def test_missing_counts_uses_live_collection_not_zero(db):
    _add_docs(db, "products", 250)
    decision = plan_limits.evaluate_create(db, COMPANY, plan_limits.PRODUCTS)
    assert decision["current"] == 250
    assert decision["allowed"] is False
    assert "Products limit reached" in decision["message"]
    assert "Starter" in decision["message"]


def test_missing_plan_is_uncapped_max(monkeypatch):
    store = FakeFirestore()
    store.docs[f"companies/{COMPANY}"] = {"companyName": "Legacy"}
    _add_docs(store, "products", 500)
    monkeypatch.setattr(writes, "_client", lambda: store)
    decision = plan_limits.evaluate_create(store, COMPANY, plan_limits.PRODUCTS)
    assert decision["allowed"] is True
    assert decision["limit"] is None


def test_override_raises_the_cap(db):
    db.docs[f"companies/{COMPANY}"]["plan"]["limitOverrides"] = {"products": 400}
    _add_docs(db, "products", 250)
    decision = plan_limits.evaluate_create(db, COMPANY, plan_limits.PRODUCTS)
    assert decision["limit"] == 400
    assert decision["allowed"] is True


def test_published_catalog_beats_the_seed(db):
    db.docs["plans/starter"] = {"label": "Starter Plus", "limits": {"products": 2}}
    _add_docs(db, "products", 2)
    decision = plan_limits.evaluate_create(db, COMPANY, plan_limits.PRODUCTS)
    assert decision["limit"] == 2
    assert decision["plan_label"] == "Starter Plus"
    assert decision["allowed"] is False


def test_create_product_rejected_at_cap(db):
    _add_docs(db, "products", 250)
    result = writes.create_product(COMPANY, "Soap", 1, "Shelf 1")
    assert result["success"] is False
    assert "Products limit reached" in result["error"]
    assert "250" in result["error"]
    products = [
        path
        for path in db.docs
        if path.startswith(f"companies/{COMPANY}/products/")
    ]
    assert len(products) == 250


def test_create_product_succeeds_under_cap_and_records_counts(db):
    _add_docs(db, "products", 10)
    result = writes.create_product(COMPANY, "Soap", 1, "Shelf 1")
    assert result["success"] is True
    assert db.docs[f"companies/{COMPANY}"]["counts"]["products"] == 11


def test_legacy_company_without_counts_can_create_under_cap(db):
    assert "counts" not in db.docs[f"companies/{COMPANY}"]
    result = writes.create_product(COMPANY, "Soap", 0, "Shelf 1")
    assert result["success"] is True
    assert db.docs[f"companies/{COMPANY}"]["counts"]["products"] == 1


def test_create_purchase_order_rejected_at_cap(db):
    _add_docs(db, "purchaseOrders", 100)
    product = ProductFact(id="p1", barcode="111", name="Soap", quantity=1, cost_price=2.0)
    result = writes.create_purchase_order(product, 5, "Acme", COMPANY)
    assert result["success"] is False
    assert "Purchase orders limit reached" in result["error"]
    pos = [
        path
        for path in db.docs
        if path.startswith(f"companies/{COMPANY}/purchaseOrders/")
    ]
    assert len(pos) == 100


def test_create_purchase_order_succeeds_under_cap(db):
    product = ProductFact(id="p1", barcode="111", name="Soap", quantity=1, cost_price=2.0)
    result = writes.create_purchase_order(product, 5, "Acme", COMPANY)
    assert result["success"] is True
    assert db.docs[f"companies/{COMPANY}"]["counts"]["purchaseOrders"] == 1


def test_create_invoice_rejected_at_cap(db):
    _add_docs(db, "invoices", 100)
    result = writes.create_invoice(COMPANY, {"invoiceNumber": "INV-1"})
    assert result["success"] is False
    assert "Invoices limit reached" in result["error"]
    invoices = [
        path for path in db.docs if path.startswith(f"companies/{COMPANY}/invoices/")
    ]
    assert len(invoices) == 100


def test_create_invoice_succeeds_under_cap(db):
    result = writes.create_invoice(COMPANY, {"invoiceNumber": "INV-1"})
    assert result["success"] is True
    assert db.docs[f"companies/{COMPANY}"]["counts"]["invoices"] == 1


def test_create_sales_order_rejected_at_cap(db):
    _add_docs(db, "salesOrders", 100)
    result = writes.create_sales_order(COMPANY, {"customerName": "Acme"})
    assert result["success"] is False
    assert "Sales orders limit reached" in result["error"]
    orders = [
        path
        for path in db.docs
        if path.startswith(f"companies/{COMPANY}/salesOrders/")
    ]
    assert len(orders) == 100


def test_create_sales_order_succeeds_under_cap(db):
    result = writes.create_sales_order(COMPANY, {"customerName": "Acme"})
    assert result["success"] is True
    assert db.docs[f"companies/{COMPANY}"]["counts"]["salesOrders"] == 1


def test_stale_low_counter_cannot_bypass_live_documents(db):
    db.docs[f"companies/{COMPANY}"]["counts"] = {"products": 1}
    _add_docs(db, "products", 250)
    result = writes.create_product(COMPANY, "Soap", 1, "Shelf 1")
    assert result["success"] is False
    assert "Products limit reached" in result["error"]


def test_pro_plan_does_not_cap_invoices(monkeypatch):
    store = _seed(plan_id="pro")
    _add_docs(store, "invoices", 5000)
    monkeypatch.setattr(writes, "_client", lambda: store)
    result = writes.create_invoice(COMPANY, {"invoiceNumber": "INV-9"})
    assert result["success"] is True
