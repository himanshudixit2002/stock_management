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
  counted as if they had cost something; 0 turns it off anywhere.
* **Platform admins** (``superAdmins/{uid}``, which no app can write) have no limit, so that
  the live server can be tried with the real model too.

It stops before the next call, not in the middle of one, so the last one can go a few
rupees over.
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
from typing import Any, Dict, NamedTuple, Optional, Sequence, Tuple

import db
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


class Payer(NamedTuple):
    """Whom a request is counted for: the ids of two documents in ``ai_spending``, and who asks."""

    device: str
    person: str
    uid: str


_payer: ContextVar[Optional[Payer]] = ContextVar("payer", default=None)
_lock = threading.Lock()
_known: Dict[str, float] = {}            # what the database said, and what was saved since
_unsaved: Dict[str, float] = {}
_looked: Dict[Payer, float] = {}         # when
_free: set = set()                       # the platform admins among them


def forget() -> None:
    """For tests."""
    _payer.set(None)
    with _lock:
        for kept in (_known, _unsaved, _looked, _free):
            kept.clear()


# ---------------------------------------------------------------------------
# Who pays
# ---------------------------------------------------------------------------


def _now() -> datetime:
    return datetime.now(_IST)


def _name(kind: str, value: str) -> str:
    return f"{_now():%Y%m}_{kind}_{hashlib.sha256(value.encode('utf-8')).hexdigest()[:32]}"


def pay_by(uid: str, device: Any) -> None:
    """The rest of this request is counted for [device] of [uid]. One that only practises costs nothing."""
    if DEVICE_RUPEES <= 0 or device == practice.DEVICE:
        _payer.set(None)
        return
    named = device if isinstance(device, str) and _DEVICE.match(device) else ""
    _payer.set(Payer(_name("device", named or f"unnamed:{uid}"), _name("person", uid), uid))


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


def _docs(client: Any, payer: Payer) -> Tuple[Any, Any]:
    kept = client.collection("ai_spending")
    return kept.document(payer.device), kept.document(payer.person)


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


def used_up() -> bool:
    """Whether whoever asks has had their month's worth. May look into the database: not on the event loop."""
    payer = _payer.get()
    if payer is None:
        return False
    _look(payer)
    return payer.uid not in _free and (_spent(payer.device) >= DEVICE_RUPEES or 0 < PERSON_RUPEES <= _spent(payer.person))


def count(model: str, usage: Dict[str, Any]) -> None:
    """Adds a call to the sums, and saves them before the reply goes out: between requests
    Cloud Run gives a server no time to do it. Not on the event loop."""
    payer = _payer.get()
    if payer is None or payer.uid in _free:
        return
    cost = rupees(model, usage)
    with _lock:
        for name in (payer.device, payer.person):
            _unsaved[name] = _unsaved.get(name, 0.0) + cost
    _save(payer)


def _save(payer: Payer) -> None:
    client = db.client()
    if client is None:
        return
    with _lock:
        owed = {name: _unsaved.pop(name, 0.0) for name in (payer.device, payer.person)}
        for name, cost in owed.items():
            _known[name] = _known.get(name, 0.0) + cost
    try:
        from google.cloud import firestore

        batch = client.batch()
        for doc in _docs(client, payer):
            batch.set(doc, {"rupees": firestore.Increment(owed[doc.id]), "calls": firestore.Increment(1), "last": datetime.now(timezone.utc)}, merge=True)
        batch.commit(retry=_soon(), timeout=2)
    except Exception as exc:
        print(f"[spending] could not be saved: {type(exc).__name__}")
        with _lock:                      # it goes along with the next one
            for name, cost in owed.items():
                _known[name] = _known.get(name, 0.0) - cost
                _unsaved[name] = _unsaved.get(name, 0.0) + cost
