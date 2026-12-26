"""What a device may cost in a month.

Google is paid for every question, bill and photo. One device may use ``DEVICE_RUPEES`` of
that in a month, so that nobody can run up a bill by sending files all day. When it is used
up, whatever needs no model still works, and on the 1st it starts again.

* **A device says itself which one it is** (``x-device-id``). An Android phone gives the same
  name after the app was removed and put on again, whoever signs in. A browser makes its name
  up and forgets it with its data, and a program can send any name. So a person has a limit
  too, over all their devices: ``PERSON_RUPEES``. Apps that send no name count by person.
* **Nothing is counted on a developer's machine**, only where the server is hosted. Set
  ``AI_RUPEES_PER_DEVICE`` to try it there, with practice answers (``practice.py``) that are
  counted as if they had cost something. Where it is hosted, 0 is no limit for a device.
* **Platform admins** (``superAdmins/{uid}``, which no app can write) have no limit, so that
  the live server can be tried with the real model too.

Whoever runs the platform sets this from the app, without a new server
(``platformConfig/ai``): other limits, one for a whole company, and a switch that stops
every model. For one company its plan says more: a limit of its own (``plan.aiRupees``), and
whether it has Nova, bills from photos and products by video at all. One that was stopped or
deleted has none of them.

It stops before the next call, not in the middle of one, so the last one can go a few
rupees over. What was changed is known here within ``FRESH_SECONDS``.
"""

from __future__ import annotations

import hashlib
import math
import os
import re
import threading
import time
from contextvars import ContextVar
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, NamedTuple, Optional, Sequence, Tuple

import db
import plan_limits
import practice

DEVICE_RUPEES = float(os.environ.get("AI_RUPEES_PER_DEVICE") or (100 if practice.HOSTED else 0))
# A phone, the computer in the shop and one more, each to the full.
PERSON_RUPEES = float(os.environ.get("AI_RUPEES_PER_PERSON") or 3 * DEVICE_RUPEES)

# Dollars for a million tokens in and out, as Google asks outside its "global" address (December 2026).
_PRICES: Dict[str, Tuple[float, float]] = {
    "gemini-3.5-flash-lite": (0.33, 2.75),
    "gemini-3.5-flash": (1.65, 9.90),
    "gemini-2.5-flash": (0.30, 2.50),
}
_DEAREST = max(_PRICES.values())
# What was sent before and is still remembered there costs a tenth.
_REMEMBERED = 0.1
# About 93 for a dollar in December 2026, and 18% GST on top.
RUPEES_PER_DOLLAR = float(os.environ.get("RUPEES_PER_DOLLAR") or 110)

# How long a sum from the database is good for. This server adds its own to it meanwhile.
FRESH_SECONDS = 60.0
_MOST_KEPT = 2000
_IST = timezone(timedelta(hours=5, minutes=30))
_DEVICE = re.compile(r"^[A-Za-z0-9_-]{8,80}$")


# What each thing the model is asked for belongs to, by the ids of the app's features. The
# setup talk belongs to none: a shop without Nova is set up with her help all the same.
_FEATURE = {"setup": "", "bill": "billPhotos", "bill_again": "billPhotos", "bill_names": "billPhotos",
            "shop_scan": "shopScan", "shop_scan_again": "shopScan"}
_NOVA = "aiAssistant"
_KINDS = ("device", "person", "company")


class Payer(NamedTuple):
    """Whom a request is counted for: the ids of the documents in ``ai_spending``, and who asks."""

    device: str
    person: str
    uid: str
    company: str = ""

    @property
    def names(self) -> Tuple[str, ...]:
        return tuple(name for name in (self.device, self.person, self.company) if name)


class Rules(NamedTuple):
    """What the control room says for one company. None is nothing said: then it is as usual."""

    on: bool = True
    device: Optional[float] = None
    person: Optional[float] = None
    company: Optional[float] = None
    closed: frozenset = frozenset()          # features this company does not have


_payer: ContextVar[Optional[Payer]] = ContextVar("payer", default=None)
_company: ContextVar[str] = ContextVar("paying_company", default="")
_lock = threading.Lock()
_known: Dict[str, float] = {}            # what the database said, and what was saved since
_unsaved: Dict[str, float] = {}
_looked: Dict[Payer, float] = {}         # when
_free: set = set()                       # the platform admins among them
_rules: Dict[str, Tuple[float, Rules]] = {}      # by company


def forget() -> None:
    """For tests."""
    _payer.set(None)
    _company.set("")
    with _lock:
        for kept in (_known, _unsaved, _looked, _free, _rules):
            kept.clear()


# ---------------------------------------------------------------------------
# Who pays
# ---------------------------------------------------------------------------


def _now() -> datetime:
    return datetime.now(_IST)


def _month() -> str:
    return f"{_now():%Y%m}"


def _hash(value: str) -> str:
    return hashlib.sha256(value.encode("utf-8")).hexdigest()[:32]


def _name(kind: str, value: str) -> str:
    return f"{_month()}_{kind}_{_hash(value)}"


def pay_by(uid: str, device: Any, company_id: str = "") -> None:
    """The rest of this request is counted for [device] of [uid], in [company_id]. One that only
    practises costs nothing."""
    _company.set(company_id)
    if (DEVICE_RUPEES <= 0 and not practice.HOSTED) or device == practice.DEVICE:
        _payer.set(None)
        return
    named = device if isinstance(device, str) and _DEVICE.match(device) else ""
    _payer.set(Payer(_name("device", named or f"unnamed:{uid}"), _name("person", uid), uid, _name("company", company_id) if company_id else ""))


def starts_again() -> str:
    """The day the next month begins: "1 January"."""
    return f"1 {_now().replace(day=1) + timedelta(days=32):%B}"


# ---------------------------------------------------------------------------
# How much it was
# ---------------------------------------------------------------------------


def rupees(model: str, usage: Dict[str, Any]) -> float:
    """What a call cost, from the ``usageMetadata`` of its reply."""
    known = max((name for name in _PRICES if model.startswith(name)), key=len, default="")
    price_in, price_out = _PRICES.get(known, _DEAREST)

    def tokens(name: str) -> int:
        return max(0, int(usage.get(name) or 0))

    cached = min(tokens("cachedContentTokenCount"), tokens("promptTokenCount"))
    read = tokens("promptTokenCount") - cached * (1 - _REMEMBERED)
    written = tokens("candidatesTokenCount") + tokens("thoughtsTokenCount")
    return (read * price_in + written * price_out) / 1e6 * RUPEES_PER_DOLLAR


def _about(part: Dict[str, Any]) -> int:
    """How many tokens [part] is at most, by its kind and length."""
    file = part.get("inlineData")
    if not file:
        return math.ceil(len(str(part.get("text") or "").encode("utf-8")) / 4)
    kind = str(file.get("mimeType") or "")
    if kind.startswith("audio/"):
        # 32 for a second, and a second is 750 bytes at the very least, 1,000 in base64.
        return math.ceil(len(file.get("data") or "") / 1000 * 32)
    return 1200 if kind.startswith("image/") else 20_000          # a longer PDF is not read


def unseen(contents: Sequence[Dict[str, Any]], seconds: float, max_tokens: int) -> Dict[str, int]:
    """The usage of a call whose reply was not waited for: Google went on writing, and says nothing."""
    sent = sum(_about(part) for content in contents for part in content.get("parts") or [])
    return {"promptTokenCount": sent, "candidatesTokenCount": min(max_tokens, int(seconds * 200))}


# ---------------------------------------------------------------------------
# The sums
# ---------------------------------------------------------------------------


def _docs(client: Any, payer: Payer) -> List[Any]:
    kept = client.collection("ai_spending")
    return [kept.document(name) for name in payer.names]


def _soon() -> Any:
    """Once more after a hiccup. By itself the library tries for five minutes, and an answer waits for it."""
    from google.api_core.retry import Retry

    return Retry(initial=0.1, maximum=0.5, timeout=2)


def _look(payer: Payer) -> None:
    """Reads what is known about [payer], unless that was just done."""
    now = time.monotonic()
    if payer in _looked and now - _looked[payer] < FRESH_SECONDS:
        return
    client = db.client()
    if client is None:
        return
    try:
        admin = client.collection("superAdmins").document(payer.uid)
        found = {snap.reference.path: snap for snap in client.get_all([*_docs(client, payer), admin], retry=_soon(), timeout=2)}
    except Exception as exc:
        # Go by what is known here, and try again with the next call.
        print(f"[spending] could not be read: {type(exc).__name__}")
        return
    with _lock:
        if len(_looked) >= _MOST_KEPT:
            _looked.clear()
            _known.clear()
        for doc in _docs(client, payer):
            snap = found.get(doc.path)
            _known[doc.id] = float((snap.to_dict() or {}).get("rupees") or 0) if snap is not None and snap.exists else 0.0
        (_free.add if admin.path in found and found[admin.path].exists else _free.discard)(payer.uid)
        _looked[payer] = now


def _spent(name: str) -> float:
    return _known.get(name, 0.0) + _unsaved.get(name, 0.0)


def _limit(said: Any) -> Optional[float]:
    """A limit from the control room. Below nought is none, and nought is nothing at all."""
    if isinstance(said, bool) or not isinstance(said, (int, float)):
        return None
    return math.inf if said < 0 else float(said)


def _usual(rupees_a_month: float) -> float:
    """One from the settings of this server, where nought turns it off."""
    return rupees_a_month if rupees_a_month > 0 else math.inf


def _rules_for(company_id: str) -> Rules:
    """What holds for this company, read anew every ``FRESH_SECONDS``. Where it cannot be read, what
    was known before goes on, and without that the usual."""
    now = time.monotonic()
    known = _rules.get(company_id)
    if known is not None and now - known[0] < FRESH_SECONDS:
        return known[1]
    client = db.client()
    if client is None:
        return Rules()
    try:
        said = client.collection("platformConfig").document("ai").get(timeout=2).to_dict() or {}
        company = (client.collection("companies").document(company_id).get(timeout=2).to_dict() or {}) if company_id else {}
        plan = company.get("plan") if isinstance(company.get("plan"), dict) else {}
        of_its_own = _limit(plan.get("aiRupees"))
        rules = Rules(
            on=said.get("on") is not False and str(company.get("status") or "active") == "active", device=_limit(said.get("deviceRupees")), person=_limit(said.get("personRupees")),
            company=of_its_own if of_its_own is not None else _limit(said.get("companyRupees")),
            closed=plan_limits.closed(client, company) if company_id else frozenset(),
        )
    except Exception as exc:
        print(f"[spending] the rules could not be read: {type(exc).__name__}")
        rules = known[1] if known is not None else Rules()
    with _lock:
        if len(_rules) >= _MOST_KEPT:
            _rules.clear()
        _rules[company_id] = (now, rules)
    return rules


def is_closed(company_id: str, feature: str) -> bool:
    """Whether [feature] is switched off for this company, or the AI for everybody. May look into
    the database: not on the event loop."""
    rules = _rules_for(company_id)
    return not rules.on or feature in rules.closed


def stopped(purpose: str = "") -> str:
    """Why Google may not be asked now: "off" when it was switched off, for everybody or for this
    company, "used_up" when the month's worth is gone, or "". May look into the database: not on
    the event loop."""
    rules = _rules_for(_company.get())
    if not rules.on or _FEATURE.get(purpose, _NOVA) in rules.closed:
        return "off"
    payer = _payer.get()
    if payer is None:
        return ""
    _look(payer)
    if payer.uid in _free:
        return ""
    limits = {
        payer.device: _usual(DEVICE_RUPEES) if rules.device is None else rules.device,
        payer.person: _usual(PERSON_RUPEES) if rules.person is None else rules.person,
        payer.company: math.inf if rules.company is None else rules.company,
    }
    if 0 in limits.values():
        return "off"
    return "used_up" if any(_spent(name) >= limit for name, limit in limits.items()) else ""


def count(model: str, usage: Dict[str, Any]) -> None:
    """Adds a call to the sums, and saves them before the reply goes out: between requests
    Cloud Run gives a server no time to do it. Not on the event loop."""
    payer = _payer.get()
    if payer is None or payer.uid in _free:
        return
    cost = rupees(model, usage)
    with _lock:
        for name in payer.names:
            _unsaved[name] = _unsaved.get(name, 0.0) + cost
    _save(payer)


def _save(payer: Payer) -> None:
    client = db.client()
    if client is None:
        return
    with _lock:
        owed = {name: _unsaved.pop(name, 0.0) for name in payer.names}
        for name, cost in owed.items():
            _known[name] = _known.get(name, 0.0) + cost
    try:
        from google.cloud import firestore

        batch = client.batch()
        for doc in _docs(client, payer):
            batch.set(doc, {"rupees": firestore.Increment(owed[doc.id]), "calls": firestore.Increment(1), "last": datetime.now(timezone.utc),
                            "month": doc.id.split("_")[0]}, merge=True)
        batch.commit(retry=_soon(), timeout=2)
    except Exception as exc:
        print(f"[spending] could not be saved: {type(exc).__name__}")
        with _lock:                      # it goes along with the next one
            for name, cost in owed.items():
                _known[name] = _known.get(name, 0.0) - cost
                _unsaved[name] = _unsaved.get(name, 0.0) + cost


# ---------------------------------------------------------------------------
# For the control room
# ---------------------------------------------------------------------------


def of_month(month: str = "") -> Dict[str, Any]:
    """What a month cost, and whom: every company and person by their id. The sums themselves name
    nobody, so the names are found again by going through everybody there is."""
    import voice_cloud
    from google.cloud.firestore_v1.base_query import FieldFilter

    import accounts

    month = month if re.match(r"^20\d{4}$", month or "") else _month()
    client = db.client()
    if client is None:
        raise RuntimeError("no database")
    sums: Dict[str, Dict[str, Dict[str, Any]]] = {kind: {} for kind in _KINDS}
    for snap in client.collection("ai_spending").where(filter=FieldFilter("month", "==", month)).stream():
        _, kind, key = snap.id.split("_", 2)
        if kind in sums:
            sums[kind][key] = snap.to_dict() or {}

    def named(kind: str, ids: Any) -> List[Dict[str, Any]]:
        rows = [{"id": one, "rupees": round(float(sums[kind][_hash(one)].get("rupees") or 0), 2), "calls": int(sums[kind][_hash(one)].get("calls") or 0)}
                for one in ids if _hash(one) in sums[kind]]
        return sorted(rows, key=lambda row: row["rupees"], reverse=True)

    companies = named("company", [snap.id for snap in client.collection("companies").select(["__name__"]).stream()]) if sums["company"] else []
    people = named("person", [one.uid for one in accounts.every()]) if sums["person"] else []
    voice = client.collection("system").document(f"nova_voice_{month}").get().to_dict() or {}
    return {
        "month": month, "total": round(sum(float(one.get("rupees") or 0) for one in sums["person"].values()), 2),
        "calls": sum(int(one.get("calls") or 0) for one in sums["person"].values()), "devices": len(sums["device"]),
        "companies": companies, "people": people,
        "usual": {"deviceRupees": DEVICE_RUPEES, "personRupees": PERSON_RUPEES},
        "voice": {"chars": int(voice.get("chars") or 0), "limit": voice_cloud.MONTHLY_CHARS},
    }
