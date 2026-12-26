"""What every test here stands on: no network, no login, a clean slate, and made-up shops.

A line is said with ``Talk``. The model answers only what a test puts into its mouth
(``read=``, ``writes=``); otherwise it is away, so whatever is answered then was known
without it. A reply is what the app gets; ``card_of`` and ``words_of`` look at it.
"""

from __future__ import annotations

import os
import sys

# Before the first import of the server. Set and empty, so that a .env file cannot fill them in.
os.environ["OFFLINE_MODE"] = "1"
for _name in ("GEMINI_API_KEY", "GOOGLE_API_KEY", "NOVA_CLOUD_VOICE", "K_SERVICE", "FLY_APP_NAME", "METRICS_TOKEN", "AI_RUPEES_PER_DEVICE", "AI_RUPEES_PER_PERSON"):
    os.environ[_name] = ""
# Here the way to Google is what is tested, and the network is shut (see [_no_network]).
os.environ["AI_REAL"] = "1"
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

import asyncio
import itertools
import json
import re
import socket
import time
from datetime import datetime, timedelta, timezone
from typing import Any, Callable, Dict, List, Optional, Sequence

import pytest

import accounts
import auth
import db
import facts as fact_layer
import language
import local_shop
import memory
import model
import money
import nova
import persona
import phrases
import practice
import spending
import testkit
import voice_cloud
import workspace_setup
from cloud import Accounts, Cloud
from evals import exam, kirana
from evals import medical as medical_shop
from facts import fact_store
from pending import pending_actions

SHOP = "test_shop"
IST = timezone(timedelta(hours=5, minutes=30))
_GIVE_UP_AFTER, _TTL = model.GIVE_UP_AFTER, pending_actions.ttl


# ---------------------------------------------------------------------------
# A clean slate
# ---------------------------------------------------------------------------


def away(*_: Any) -> str:
    raise model.ModelError("unavailable", "away")


def _no_network(self: Any, address: Any) -> None:
    raise RuntimeError(f"a test tried to reach {address}")


@pytest.fixture(autouse=True)
def clean_slate(monkeypatch):
    """Nothing of one test is there in the next, and nothing here goes out."""
    monkeypatch.setattr(socket.socket, "connect", _no_network)
    local_shop._shops.clear()
    for kept in (fact_store._cache, fact_store._versions, fact_store._gates, fact_store._began, fact_store._past,
                 pending_actions._store, pending_actions._done, auth._hits, auth._member_cache, auth._permission_cache,
                 auth._company_status_cache, auth._blocked_cache, auth._door_cache, voice_cloud._takes, voice_cloud._used, voice_cloud._people, model._async_clients):
        kept.clear()
    memory.forget()
    phrases.forget()
    spending.forget()
    practice.use("")
    model.stand_in(away)
    model.GIVE_UP_AFTER, model._client, pending_actions.ttl = _GIVE_UP_AFTER, None, _TTL
    workspace_setup.set_planner(None)
    language.use("")
    money.use("")
    persona.meet()
    yield
    model.stand_in(None)


# ---------------------------------------------------------------------------
# Time
# ---------------------------------------------------------------------------


def ist(year: int, month: int, day: int, hour: int = 12, minute: int = 0) -> datetime:
    """A moment on an Indian clock."""
    return datetime(year, month, day, hour, minute, tzinfo=IST).astimezone(timezone.utc)


def ago(days: float) -> datetime:
    return fact_layer._now() - timedelta(days=days)


@pytest.fixture
def clock(monkeypatch) -> Callable[[datetime], None]:
    """Sets the time in the shop."""
    return lambda when: monkeypatch.setattr(fact_layer, "_now", lambda: when)


# ---------------------------------------------------------------------------
# Shops
# ---------------------------------------------------------------------------

_number = itertools.count(1)


def product(name: str, stock: int = 20, price: float = 10, cost: float = 6, **more: Any) -> Dict[str, Any]:
    """A product, written the short way. Its id is its name in small letters."""
    pid = more.pop("id", re.sub(r"\W+", "_", name.lower()).strip("_") or f"p{next(_number)}")
    return {"id": pid, "barcode": pid.upper(), "name": name, "stock": stock, "min_threshold": 5, "category": "General",
            "cost_price": cost, "selling_price": price, **more}


def sold(pid: str, units: int, price: float, cost: Optional[float] = None, tax: float = 0, off: float = 0) -> Dict[str, Any]:
    """One line of a bill."""
    line = {"productId": pid, "productName": pid.title(), "quantity": units, "unitPrice": price, "taxRate": tax, "discountPercent": off}
    return line if cost is None else {**line, "unitCostAtSale": cost}


def bill(*lines: Dict[str, Any], at: Optional[datetime] = None, days: float = 0, to: str = "", paid: Optional[float] = None, due: Optional[float] = None,
         inclusive: bool = True, tax: float = 0, off: float = 0, how: str = "cash", paid_on: Optional[datetime] = None, **more: Any) -> Dict[str, Any]:
    """A bill as the app saves it. [due]: in how many days it has to be paid. [to]: the customer's name."""
    n, when = next(_number), at or ago(days)
    net = sum(ln["quantity"] * ln["unitPrice"] * (1 - ln["discountPercent"] / 100) for ln in lines)
    total = more.pop("total", net - off + (0 if inclusive else tax))
    paid = total if paid is None else paid
    return {
        "id": f"bill{n}", "invoiceNumber": f"INV-{n}", "invoiceType": "sales", "status": "paid" if paid >= total else "sent",
        "customerId": f"c_{to.lower().replace(' ', '_')}" if to else "", "customerName": to, "items": list(lines),
        "subtotal": sum(ln["quantity"] * ln["unitPrice"] for ln in lines), "totalDiscount": sum(ln["quantity"] * ln["unitPrice"] for ln in lines) - net + off,
        "invoiceDiscount": off, "totalTax": tax, "taxInclusive": inclusive, "taxEnabled": True, "grandTotal": total, "amountPaid": paid,
        "invoiceDate": when, "dueDate": when if due is None else ago(-due), "updatedAt": when,
        "payments": [{"id": "p", "amount": paid, "date": paid_on or when, "method": how}] if paid else [], **more,
    }


def moved(pid: str, units: int, days: float = 0, kind: str = "stock_out", at: Optional[datetime] = None, **more: Any) -> Dict[str, Any]:
    """A move of stock as the app writes it down."""
    return {"id": f"move{next(_number)}", "productId": pid, "productName": pid.title(), "type": kind, "quantity": units, "date": at or ago(days), **more}


def customers(*names: str) -> List[Dict[str, Any]]:
    return [{"id": f"c_{n.lower().replace(' ', '_')}", "name": n, "phone": f"98765{i:05d}"} for i, n in enumerate(names)]


def open_shop(products: Sequence[Dict[str, Any]], shop: str = SHOP, expenses: Sequence[Dict[str, Any]] = (), **more: Any) -> Any:
    """Puts a shop there, and returns what is known about it."""
    testkit.seed(list(products), company_id=shop, **more)
    local_shop.shop(shop)["expenses"] = list(expenses)
    return fact_store.get(shop, force=True)


@pytest.fixture
def grocery() -> str:
    """The neighbourhood shop of ``evals/kirana.py``."""
    exam.shop(kirana.COMPANY)
    return kirana.COMPANY


@pytest.fixture
def chemist() -> str:
    """The chemist of ``evals/medical.py``, whose figures ``medical.truth()`` works out by itself."""
    medical_shop.shop()
    return medical_shop.COMPANY


# ---------------------------------------------------------------------------
# Talking
# ---------------------------------------------------------------------------


class Talk:
    """A chat with Nova as the app holds it: the last lines go along with each new one.

    ``read``: the forms a model reads in this line (it has to be asked, or the test proves
    nothing); ``maybe``: the same where it is no matter whether it is asked. ``writes``: the
    words it writes for an advice or a how-to. ``raw``: its whole reply, however broken.
    """

    _session = itertools.count(1)

    def __init__(self, shop: str = SHOP, can: Optional[Sequence[str]] = ("*",), app: bool = True, session: str = ""):
        self.shop, self.can, self.app = shop, None if can is None else set(can), app
        self.session = session or f"session{next(self._session)}"
        self.before: List[Any] = []
        self.asked: List[tuple] = []         # (what for, what it was told) of every call to the model
        self.rules: Dict[str, str] = {}      # and what it was to go by, the last time

    def model(self, read: Any = None, writes: Optional[str] = None, raw: Optional[str] = None) -> Callable[..., str]:
        def answer(purpose: str, system: str, parts: List[Dict[str, Any]], schema: Any) -> str:
            self.asked.append((purpose, "".join(p.get("text", "") for p in parts)))
            self.rules[purpose] = system
            if purpose == "reader" and (raw is not None or read is not None):
                return raw if raw is not None else json.dumps({"lang": "en", "asks": read if isinstance(read, list) else [read]})
            if purpose != "reader" and writes is not None:
                return writes
            raise model.ModelError("unavailable", "away")

        return answer

    def line(self, text: str, **more: Any) -> nova.Line:
        return nova.Line(text, self.shop, self.session, self.can, app_can=self.app, before=self.before[-4:], **more)

    def __call__(self, text: str, read: Any = None, writes: Optional[str] = None, raw: Optional[str] = None, maybe: Any = None, **more: Any) -> Dict[str, Any]:
        model.stand_in(self.model(read or maybe, writes, raw))
        before = len(self.asked)
        reply = asyncio.run(nova.turn(self.line(text, **more), fact_store.get(self.shop)))
        if read is not None or raw is not None:
            assert len(self.asked) > before, f"{text!r} is a known sentence: the model was not asked"
        self.before += [(True, text), (False, reply["answer"])]
        return reply


def words_of(reply: Dict[str, Any]) -> str:
    """The first paragraph as it is heard, without the stars."""
    return re.sub(r"[*_`]", "", reply["answer"].split("\n\n")[0])


def card_of(reply: Dict[str, Any]) -> Dict[str, Any]:
    card = reply["pending_action"]
    assert card is not None, f"no card: {reply['answer']}"
    return card


def options_of(reply: Dict[str, Any]) -> List[str]:
    return [o["name"] for o in reply["clarification_options"] or []]


def stock(shop: str, name: str) -> int:
    """What is on the shelf now, by the shop's own records."""
    return next(p["quantity"] for p in local_shop.rows(shop, "products") if name.lower() in p["name"].lower())


def everything(reply: Any) -> str:
    """All there is in a reply, as one text to look for something that must not be there."""
    return json.dumps(reply, ensure_ascii=False, default=str)


# ---------------------------------------------------------------------------
# The real server, with a made-up database behind it
# ---------------------------------------------------------------------------


@pytest.fixture
def cloud(monkeypatch) -> Cloud:
    """A database. With it, what runs is what runs on Cloud Run."""
    made = Cloud()
    monkeypatch.setattr(db, "client", lambda: made)
    return made


def saved(name: str, stock: int = 20, price: float = 10, cost: float = 6, **more: Any) -> Dict[str, Any]:
    """A product as the database has it."""
    doc = testkit.document(product(name, stock, price, cost, **more))
    return {"heldQuantity": 0, "baseUnit": "pcs", **doc, "createdAt": ago(200)}


class Api:
    """The web server as phones reach it. Who somebody is, is what their token says."""

    def __init__(self, cloud: Cloud):
        from fastapi.testclient import TestClient

        import main

        self.cloud, self.app, self.accounts = cloud, main.app, Accounts()
        self.client = TestClient(main.app, raise_server_exceptions=False)

    def headers(self, who: str, shop: str, device: str = "") -> Dict[str, str]:
        return {"Authorization": f"Bearer {who}", "x-company-id": shop, **({"x-device-id": device} if device else {})}

    def post(self, path: str, who: str, shop: str, **body: Any) -> Any:
        return self.client.post(path, json=body, headers=self.headers(who, shop))

    def ask(self, who: str, shop: str, question: str, **body: Any) -> Dict[str, Any]:
        reply = self.post("/api/chat", who, shop, question=question, client_actions=True, **body)
        assert reply.status_code == 200, reply.text
        return reply.json()

    def stream(self, who: str, shop: str, question: str, **body: Any) -> List[Dict[str, Any]]:
        reply = self.post("/api/chat/stream", who, shop, question=question, client_actions=True, **body)
        assert reply.status_code == 200, reply.text
        return [json.loads(ln[6:]) for ln in reply.text.splitlines() if ln.startswith("data: ")]


@pytest.fixture
def api(cloud, monkeypatch) -> Api:
    monkeypatch.setattr(auth, "_OFFLINE", False)

    def claims(token: str) -> Dict[str, Any]:
        """A pass says who it is, and "ravi@60" that it was given out, for a password, 60 seconds ago."""
        if token.startswith("forged"):
            raise auth.HTTPException(status_code=401, detail={"error": "invalid_token"})
        uid, _, seconds = token.partition("@")
        since = int(time.time()) + 1 - int(seconds or 0)
        return {"uid": uid, "iat": since, "auth_time": since}

    monkeypatch.setattr(auth, "_claims", claims)
    made = Api(cloud)
    monkeypatch.setattr(accounts, "_auth", lambda: made.accounts)
    return made

