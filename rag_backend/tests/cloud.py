"""Firestore and the sign-in accounts, kept in memory, as far as this server uses them.

What runs on the real server is the half that talks to the database: transactions,
queries, a card that has to be found by another machine. With this in the place of
``db.client`` that half is what is tested, and not only the made-up shops next to it.
"""

from __future__ import annotations

import copy
import time
import uuid
from collections import Counter
from types import SimpleNamespace
from typing import Any, Callable, Dict, List, Optional

from google.api_core.exceptions import Aborted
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

    def collections(self) -> List["Query"]:
        """What lies under it, also where the document itself is gone."""
        here = self.path + "/"
        return [Query(self.cloud, here + name) for name in sorted({p[len(here):].split("/")[0] for p in self.cloud.docs if p.startswith(here)})]

    def get(self, transaction: Any = None, timeout: Any = None, field_paths: Any = None) -> Snapshot:
        self.cloud.read(self.path, transaction)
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
        self.cloud.changed(self.path)

    def update(self, data: Dict[str, Any], timeout: Any = None) -> None:
        if self.path not in self.cloud.docs:
            raise LookupError(f"no document at {self.path}")
        for key, value in data.items():
            *way, last = key.split(".")
            target = self.cloud.docs[self.path]
            for step in way:
                target = target.setdefault(step, {})
            if value is firestore.DELETE_FIELD:
                target.pop(last, None)
            elif isinstance(value, firestore.ArrayUnion):
                target[last] = [*(target.get(last) or []), *(one for one in value.values if one not in (target.get(last) or []))]
            else:
                target[last] = (target.get(last) or 0) + value.value if isinstance(value, firestore.Increment) else copy.deepcopy(value)
        self.cloud.changed(self.path)

    def delete(self, timeout: Any = None) -> None:
        self.cloud.docs.pop(self.path, None)
        self.cloud.changed(self.path)


class Query:
    """A collection, or a part of one."""

    def __init__(self, cloud: "Cloud", path: str, steps: tuple = ()):
        self.cloud, self.path, self.steps = cloud, path, steps

    @property
    def id(self) -> str:
        return self.path.rsplit("/", 1)[-1]

    def recursive(self) -> "Query":
        return self._then("recursive")

    def list_documents(self, page_size: Any = None) -> List[Document]:
        """Every document there is or was: one that is gone counts while something lies under it."""
        here = self.path + "/"
        return [Document(self.cloud, here + name) for name in sorted({p[len(here):].split("/")[0] for p in self.cloud.docs if p.startswith(here)})]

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
        self.cloud.read(self.path, transaction)
        here = self.path + "/"
        deep = ("recursive",) in self.steps
        rows = [(p, d) for p, d in list(self.cloud.docs.items()) if p.startswith(here) and (deep or "/" not in p[len(here):])]
        fields = None
        for what, *how in self.steps:
            if what == "where":
                rows = [row for row in rows if _IS[how[1]](row[1].get(how[0]), how[2])]
            elif what == "order":
                rows = sorted((r for r in rows if r[1].get(how[0]) is not None), key=lambda r: r[1][how[0]], reverse=how[1] == "DESCENDING")
            elif what == "limit":
                rows = rows[: how[0]]
            elif what == "select":
                fields = how[0]
        return iter([Snapshot(Document(self.cloud, p), {k: v for k, v in d.items() if fields is None or k in fields}) for p, d in rows])

    def count(self) -> Any:
        def get(transaction: Any = None) -> Any:
            return [[SimpleNamespace(value=sum(1 for _ in self.stream(transaction)))]]

        return SimpleNamespace(get=get)


class Transaction:
    """Writes wait for the end, as they do in the real one, and then there are all of them or none.
    Where something it has read was written by somebody else meanwhile, it is run again."""

    _max_attempts, _read_only = 5, False

    def __init__(self, cloud: "Cloud"):
        self.cloud, self._id, self.waiting, self.seen = cloud, None, [], {}

    @property
    def in_progress(self) -> bool:
        return self._id is not None

    def _begin(self, retry_id: Any = None) -> None:
        self._id, self.waiting, self.seen = b"one", [], {}

    def _clean_up(self) -> None:
        self._id, self.waiting, self.seen = None, [], {}

    _rollback = _clean_up

    def _commit(self) -> None:
        self.cloud.commits += 1
        how = self.cloud.goes_wrong.pop(self.cloud.commits, "")
        if how == "before":
            raise ConnectionError("lost on the way there")
        if self.seen and self.cloud.meanwhile:
            self.cloud.meanwhile.pop(0)()
        if any(self.cloud.versions[path] != version for path, version in self.seen.items()):
            raise Aborted("somebody else wrote it meanwhile")
        assert len(self.waiting) <= 500, "more than Firestore takes in one step"
        was = {ref.path: copy.deepcopy(self.cloud.docs.get(ref.path)) for ref, _ in self.waiting}
        try:
            for _, write in self.waiting:
                write()
        except Exception:
            for path, data in was.items():
                self.cloud.docs.pop(path, None) if data is None else self.cloud.docs.update({path: data})
            raise
        self._clean_up()
        if how == "after":
            raise ConnectionError("written, and lost on the way back")

    def set(self, ref: Document, data: Dict[str, Any], merge: bool = False) -> None:
        self.waiting.append((ref, lambda: ref.set(data, merge=merge)))

    def update(self, ref: Document, data: Dict[str, Any]) -> None:
        self.waiting.append((ref, lambda: ref.update(data)))

    def delete(self, ref: Document) -> None:
        self.waiting.append((ref, ref.delete))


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
        # How often each document and each collection was written, and what somebody else writes just
        # before the next transactions end.
        self.versions: Counter = Counter()
        self.meanwhile: List[Callable[[], Any]] = []

    def read(self, path: str, transaction: Any = None) -> None:
        self.looked_at.append(path)
        if any(part in self.broken for part in path.split("/")):
            raise ConnectionError(f"cannot reach {path}")
        if transaction is not None:
            assert not transaction.waiting, f"{path} is read after the first write: Firestore does not take that"
            transaction.seen.setdefault(path, self.versions[path])

    def changed(self, path: str) -> None:
        self.versions.update([path, path.rsplit("/", 1)[0]])

    # ---------------- what the server calls ----------------

    def collection(self, name: str) -> Query:
        return Query(self, name)

    def transaction(self, **_: Any) -> Transaction:
        return Transaction(self)

    def batch(self) -> "Batch":
        return Batch(self)

    def get_all(self, refs: Any, field_paths: Any = None, transaction: Any = None, retry: Any = None, timeout: Any = None) -> Any:
        return iter([ref.get(transaction) for ref in refs])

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


# ---------------------------------------------------------------------------
# The sign-in accounts
# ---------------------------------------------------------------------------


class UserNotFoundError(Exception):
    pass


class EmailAlreadyExistsError(Exception):
    pass


class Accounts:
    """``firebase_admin.auth``, as far as ``accounts.py`` uses it."""

    def __init__(self) -> None:
        self.users: Dict[str, Any] = {}
        self.passwords: Dict[str, str] = {}
        self.signed_out: List[str] = []
        self.away = False
        # Whom Firebase does not delete just now, though it takes the call.
        self.keeps: set = set()

    def put(self, uid: str, email: str = "", name: str = "", verified: bool = True, blocked: bool = False, days: float = 10, seen: Optional[float] = 0.1) -> None:
        """Somebody who signed up [days] ago and was last [seen] that many days ago."""
        def ago(n: float) -> int:
            return int((time.time() - n * 86400) * 1000)

        self.users[uid] = SimpleNamespace(
            uid=uid, email=email, display_name=name or None, disabled=blocked, email_verified=verified, tokens_valid_after_timestamp=ago(days),
            user_metadata=SimpleNamespace(creation_timestamp=ago(days), last_sign_in_timestamp=None if seen is None else ago(seen), last_refresh_timestamp=None if seen is None else ago(seen)),
        )

    def _here(self) -> None:
        if self.away:
            raise ConnectionError("no way there")

    def get_user(self, uid: str) -> Any:
        self._here()
        if uid not in self.users:
            raise UserNotFoundError(uid)
        return self.users[uid]

    def get_users(self, identifiers: Any) -> Any:
        self._here()
        assert len(identifiers) <= 100, "more than Firebase takes in one call"
        return SimpleNamespace(users=[self.users[one.uid] for one in identifiers if one.uid in self.users])

    def get_user_by_email(self, email: str) -> Any:
        self._here()
        for one in self.users.values():
            if one.email.lower() == email.lower():
                return one
        raise UserNotFoundError(email)

    def list_users(self) -> Any:
        self._here()
        return SimpleNamespace(iterate_all=lambda: iter(list(self.users.values())))

    def create_user(self, email: str, password: str, display_name: str = "") -> Any:
        self._here()
        if any(one.email.lower() == email.lower() for one in self.users.values()):
            raise EmailAlreadyExistsError(email)
        uid = f"made{len(self.users) + 1}"
        self.put(uid, email, display_name, verified=False, days=0, seen=None)
        self.passwords[uid] = password
        return self.users[uid]

    def update_user(self, uid: str, **what: Any) -> Any:
        one = self.get_user(uid)
        if "email" in what and any(other.email.lower() == what["email"].lower() for other in self.users.values() if other is not one):
            raise EmailAlreadyExistsError(what["email"])
        if "password" in what:
            self.passwords[uid] = what.pop("password")
            one.tokens_valid_after_timestamp = int(time.time()) * 1000
        for key, value in what.items():
            setattr(one, key, value)
        return one

    def revoke_refresh_tokens(self, uid: str) -> None:
        self.get_user(uid).tokens_valid_after_timestamp = int(time.time()) * 1000
        self.signed_out.append(uid)

    def generate_password_reset_link(self, email: str) -> str:
        return f"https://sign-in.test/new-password?for={self.get_user_by_email(email).uid}"

    def delete_users(self, uids: List[str]) -> Any:
        self._here()
        for uid in uids:
            if uid not in self.keeps:
                self.users.pop(uid, None)
        errors = [SimpleNamespace(index=at, reason="internal") for at, uid in enumerate(uids) if uid in self.keeps]
        return SimpleNamespace(success_count=len(uids) - len(errors), failure_count=len(errors), errors=errors)
