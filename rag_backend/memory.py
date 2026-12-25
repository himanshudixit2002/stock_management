"""What one conversation remembers: the last thing asked, and what was offered.

"Aur dettol ka?" needs the first, and a bare "haan" the second. The words
themselves are not kept: the app sends the last few lines with each question.

Kept for half an hour, for one person in one shop (``session_id`` is made from who
is signed in), here and in ``companies/{id}/ai_sessions``, so that the next question
may land on another machine. No app can read those documents.
"""

from __future__ import annotations

import hashlib
import threading
import time
from collections import OrderedDict
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional, Tuple

import db
from asks import Ask, ask_from

KEPT_SECONDS = 1800.0
MOST_KEPT = 4000


@dataclass
class Session:
    company_id: str
    session_id: str
    # What the last line asked for; two things in one line are both here.
    last: List[Ask] = field(default_factory=list)
    # What a bare yes would mean now, and in which words it was offered.
    offer: Optional[Ask] = None
    # The card the last reply ended with: what a mere "ok" can be about.
    card: str = ""
    turn: int = 0
    language: str = ""
    at: float = field(default_factory=time.time)

    def to_dict(self) -> Dict[str, Any]:
        return {"last": [a.to_dict() for a in self.last], "offer": self.offer.to_dict() if self.offer else None, "card": self.card, "turn": self.turn, "language": self.language}


_lock = threading.Lock()
_kept: "OrderedDict[Tuple[str, str], Session]" = OrderedDict()


def document_id(session_id: str) -> str:
    """[session_id] as a name the database takes."""
    raw = (session_id or "default").strip() or "default"
    safe = raw.replace("/", "_")
    if ".." in raw or safe.startswith("__") or len(safe) > 200:
        return "s_" + hashlib.sha256(raw.encode("utf-8")).hexdigest()[:40]
    return safe


def _document(session: Tuple[str, str]) -> Any:
    client = db.client()
    if client is None:
        return None
    return client.collection("companies").document(session[0]).collection("ai_sessions").document(document_id(session[1]))


def get(company_id: str, session_id: str) -> Session:
    key = (company_id, session_id)
    with _lock:
        found = _kept.get(key)
    if found is None:
        document = _document(key)
        if document is not None:
            try:
                snap = document.get(timeout=3)
                raw = (snap.to_dict() or {}) if snap.exists else {}
                when = raw.get("updated_at")
                state = raw.get("memory") if isinstance(raw.get("memory"), dict) else {}
                if when is not None and state:
                    found = Session(
                        company_id, session_id, [ask_from(a) for a in state.get("last") or []], ask_from(state["offer"]) if state.get("offer") else None, str(state.get("card") or ""),
                        int(state.get("turn") or 0), str(state.get("language") or ""), when.timestamp(),
                    )
            except Exception as exc:
                print(f"[memory] could not read a session: {type(exc).__name__}")
    if found is None or time.time() - found.at > KEPT_SECONDS:
        found = Session(company_id, session_id)
    return found


def keep(session: Session) -> None:
    session.at = time.time()
    key = (session.company_id, session.session_id)
    with _lock:
        _kept[key] = session
        _kept.move_to_end(key)
        while len(_kept) > MOST_KEPT:
            _kept.popitem(last=False)
    document = _document(key)
    if document is not None:
        try:
            document.set({"memory": session.to_dict(), "updated_at": datetime.now(timezone.utc)}, timeout=5)
        except Exception as exc:
            print(f"[memory] could not save a session: {type(exc).__name__}")


def forget() -> None:
    """For tests."""
    with _lock:
        _kept.clear()
