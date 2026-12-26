"""Firestore, kept in memory, as far as this server uses it.

What runs on the real server is the half that talks to the database: transactions,
queries, a card that has to be found by another machine. With this in the place of
``db.client`` that half is what is tested, and not only the made-up shops next to it.
"""

from __future__ import annotations

import copy
import uuid
from typing import Any, Dict, List

from google.cloud import firestore

_IS = {
    "==": lambda a, b: a == b, "in": lambda a, b: a in b, ">": lambda a, b: a is not None and a > b,
    ">=": lambda a, b: a is not None and a >= b, "<": lambda a, b: a is not None and a < b, "<=": lambda a, b: a is not None and a <= b,
}


class Snapshot:
    def __init__(self, ref: "Document", data: Any):
        self.reference, self.id, self.exists, self._data = ref, ref.id, data is not None, copy.deepcopy(data)

    def to_dict(self) -> Any:
        return copy.deepcopy(self._data)


class Document:
    def __init__(self, cloud: "Cloud", path: str):
        self.cloud, self.path, self.id = cloud, path, path.rsplit("/", 1)[-1]

    def collection(self, name: str) -> "Query":
        return Query(self.cloud, f"{self.path}/{name}")

    def get(self, transaction: Any = None, timeout: Any = None, field_paths: Any = None) -> Snapshot:
        self.cloud.read(self.path)
        return Snapshot(self, self.cloud.docs.get(self.path))

    def set(self, data: Dict[str, Any], merge: bool = False, timeout: Any = None) -> None:
        doc = copy.deepcopy(self.cloud.docs.get(self.path) or {}) if merge else {}
        for key, value in copy.deepcopy(data).items():
            if isinstance(value, firestore.Increment):
                doc[key] = (doc.get(key) or 0) + value.value
            elif merge and isinstance(value, dict) and isinstance(doc.get(key), dict):
                doc[key].update(value)
            else:
                doc[key] = value
        self.cloud.docs[self.path] = doc

    def update(self, data: Dict[str, Any], timeout: Any = None) -> None:
        if self.path not in self.cloud.docs:
            raise LookupError(f"no document at {self.path}")
        for key, value in data.items():
            *way, last = key.split(".")
            target = self.cloud.docs[self.path]
            for step in way:
                target = target.setdefault(step, {})
            target[last] = (target.get(last) or 0) + value.value if isinstance(value, firestore.Increment) else copy.deepcopy(value)

    def delete(self, timeout: Any = None) -> None:
        self.cloud.docs.pop(self.path, None)


class Query:
    """A collection, or a part of one."""

    def __init__(self, cloud: "Cloud", path: str, steps: tuple = ()):
        self.cloud, self.path, self.steps = cloud, path, steps

    def _then(self, *step: Any) -> "Query":
        return Query(self.cloud, self.path, (*self.steps, step))

    def document(self, name: str = "") -> Document:
        return Document(self.cloud, f"{self.path}/{name or uuid.uuid4().hex[:12]}")

    def where(self, filter: Any = None) -> "Query":
        return self._then("where", filter.field_path, filter.op_string, filter.value)

    def order_by(self, field: str, direction: str = "ASCENDING") -> "Query":
        return self._then("order", field, direction)

    def limit(self, n: int) -> "Query":
        return self._then("limit", n)

    def select(self, fields: List[str]) -> "Query":
        return self._then("select", list(fields))

    def stream(self, transaction: Any = None) -> Any:
        self.cloud.read(self.path)
        here = self.path + "/"
        rows = [(p, d) for p, d in list(self.cloud.docs.items()) if p.startswith(here) and "/" not in p[len(here):]]
        fields = None
        for what, *how in self.steps:
            if what == "where":
                rows = [row for row in rows if _IS[how[1]](row[1].get(how[0]), how[2])]
            elif what == "order":
                rows = sorted((r for r in rows if r[1].get(how[0]) is not None), key=lambda r: r[1][how[0]], reverse=how[1] == "DESCENDING")
            elif what == "limit":
                rows = rows[: how[0]]
            else:
                fields = how[0]
        return iter([Snapshot(Document(self.cloud, p), {k: v for k, v in d.items() if fields is None or k in fields}) for p, d in rows])

    def count(self) -> Any:
        n = sum(1 for _ in self.stream())
        return type("Counted", (), {"get": lambda _, transaction=None: [[type("Number", (), {"value": n})()]]})()


class Transaction:
    """Writes wait for the end, as they do in the real one."""

    _max_attempts, _read_only = 1, False

    def __init__(self, cloud: "Cloud"):
        self.cloud, self._id, self.waiting = cloud, None, []

    @property
    def in_progress(self) -> bool:
        return self._id is not None

    def _begin(self, retry_id: Any = None) -> None:
        self._id, self.waiting = b"one", []

    def _clean_up(self) -> None:
        self._id, self.waiting = None, []

    _rollback = _clean_up

    def _commit(self) -> None:
        self.cloud.commits += 1
        how = self.cloud.goes_wrong.pop(self.cloud.commits, "")
        if how == "before":
            raise ConnectionError("lost on the way there")
        for write in self.waiting:
            write()
        self._clean_up()
        if how == "after":
            raise ConnectionError("written, and lost on the way back")

    def set(self, ref: Document, data: Dict[str, Any], merge: bool = False) -> None:
        self.waiting.append(lambda: ref.set(data, merge=merge))

    def update(self, ref: Document, data: Dict[str, Any]) -> None:
        self.waiting.append(lambda: ref.update(data))

    def delete(self, ref: Document) -> None:
        self.waiting.append(ref.delete)


class Batch(Transaction):
    """The same, begun by its first write."""

    def commit(self, retry: Any = None, timeout: Any = None) -> None:
        self._commit()


class Cloud:
    def __init__(self) -> None:
        self.docs: Dict[str, Dict[str, Any]] = {}
        # What was looked at, and what cannot be reached just now.
        self.looked_at: List[str] = []
        self.broken: set = set()
        # How many transactions there were, and which of them go wrong: {3: "before"} or {3: "after"} it was written.
        self.commits = 0
        self.goes_wrong: Dict[int, str] = {}

    def read(self, path: str) -> None:
        self.looked_at.append(path)
        if any(part in self.broken for part in path.split("/")):
            raise ConnectionError(f"cannot reach {path}")

    # ---------------- what the server calls ----------------

    def collection(self, name: str) -> Query:
        return Query(self, name)

    def transaction(self, **_: Any) -> Transaction:
        return Transaction(self)

    def batch(self) -> "Batch":
        return Batch(self)

    def get_all(self, refs: Any, field_paths: Any = None, transaction: Any = None, retry: Any = None, timeout: Any = None) -> Any:
        return iter([ref.get() for ref in refs])

    # ---------------- what a test calls ----------------

    def put(self, shop: str, collection: str, *rows: Dict[str, Any]) -> None:
        for row in rows:
            self.docs[f"companies/{shop}/{collection}/{row['id']}"] = {k: copy.deepcopy(v) for k, v in row.items() if k != "id"}

    def open(self, shop: str, *products: Dict[str, Any], company: Any = None, **collections: Any) -> None:
        """A whole shop at once: its settings, its products, and rows of anything else."""
        self.docs[f"companies/{shop}"] = {"name": "A shop", "status": "active", **(company or {})}
        self.put(shop, "products", *products)
        for collection, rows in collections.items():
            self.put(shop, collection, *rows)

    def rows(self, shop: str, collection: str) -> Dict[str, Dict[str, Any]]:
        here = f"companies/{shop}/{collection}/"
        return {p[len(here):]: d for p, d in self.docs.items() if p.startswith(here) and "/" not in p[len(here):]}

    def member(self, shop: str, uid: str, *can: str, role: str = "") -> None:
        """[uid] works in [shop] and may do what [can] says; with role="admin", everything."""
        self.put(shop, "members", {"id": uid, "role": role or "staff", "roleId": f"role_{uid}"})
        self.put(shop, "roles", {"id": f"role_{uid}", "permissions": {name: True for name in can}})
