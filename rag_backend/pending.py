"""
Server-side pending-action store for the confirm-before-write flow.

The previous implementation rendered a confirmation table into markdown and
then, on the next turn, scraped its own rendered output back out with regexes
to work out what to execute. That breaks the moment the wording or the table
layout changes, and it silently executed the wrong thing when the scrape
half-matched.

Here the structured action is held server-side and looked up by
(company_id, session_id), so confirming executes exactly what was previewed.

It is also mirrored to Firestore. In-memory alone is correct only while one
container serves both turns; the moment Cloud Run scales past a single
instance, a confirm can land somewhere that never saw the preview and silently
do nothing. Memory stays the fast path; Firestore makes it correct.
"""

from __future__ import annotations

import os
import re
import threading
import time
import uuid
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, Optional

TTL_SECONDS = 600.0
MAX_ENTRIES = 2000

_EDIT_RE = re.compile(
    r"^(?:please\s+)?(?:make it|change (?:it|that) to|change to|actually|"
    r"instead|bana do|usko)\s*(\d{1,5})(?:\s*(?:units?|pcs))?\s*$"
    r"|^(\d{1,5})\s*(?:instead|please)?\s*$",
    re.IGNORECASE,
)

CONFIRM_WORDS = {
    "confirm", "yes", "yeah", "yep", "y", "ok", "okay", "sure", "proceed",
    "do it", "apply", "approve", "go ahead", "confirmed", "please do",
    "yes please", "yes do it", "correct", "right",
    "haan", "han", "ha", "ji haan", "theek hai", "thik hai", "kar do",
    "karo", "haan kar do", "yes kar do",
}

CANCEL_WORDS = {
    "no", "nope", "cancel", "stop", "abort", "nevermind", "never mind",
    "don't", "dont", "forget it", "no thanks",
    "nahi", "nahin", "mat karo", "rehne do", "cancel karo", "mat kar",
}


def _norm(text: str) -> str:
    # Commas are ordinary in a spoken cancel — "no, cancel that" — and leaving
    # them in made the phrase miss every cancel word, so the preview stayed
    # armed and the next turn went to the model.
    cleaned = (text or "").lower()
    for mark in ("!", ".", ",", "?", ";", ":"):
        cleaned = cleaned.replace(mark, " ")
    return " ".join(cleaned.split())


def is_confirmation(text: str) -> bool:
    t = _norm(text)
    if not t or len(t) > 40:
        return False
    return t in CONFIRM_WORDS or any(
        t.startswith(w + " ") or t.endswith(" " + w) for w in CONFIRM_WORDS
    )


def is_cancellation(text: str) -> bool:
    t = _norm(text)
    if not t or len(t) > 40:
        return False
    return t in CANCEL_WORDS or any(t.startswith(w + " ") for w in CANCEL_WORDS)


def preview_edit_quantity(text: str) -> Optional[int]:
    """The new quantity in a follow-up like ``make it 20``, or None."""
    t = _norm(text)
    if not t or len(t) > 40:
        return None
    if is_confirmation(t) or is_cancellation(t):
        return None
    match = _EDIT_RE.search(t)
    if not match:
        return None
    raw = match.group(1) or match.group(2)
    try:
        qty = int(raw)
    except (TypeError, ValueError):
        return None
    return qty if qty > 0 else None


def is_preview_edit(text: str) -> bool:
    return preview_edit_quantity(text) is not None


def stamp_action(action: Dict[str, Any], ttl_seconds: float = TTL_SECONDS) -> Dict[str, Any]:
    """Attach backward-compatible confirm metadata to a pending action."""
    stamped = dict(action)
    stamped.setdefault("action_id", str(uuid.uuid4()))
    expires = datetime.now(timezone.utc) + timedelta(seconds=ttl_seconds)
    stamped.setdefault("expires_at", expires.isoformat())
    if "preview" not in stamped:
        stamped["preview"] = preview_from_action(stamped)
    return stamped


def preview_from_action(action: Dict[str, Any]) -> Dict[str, Any]:
    """Structured before/after the confirm card can render without parsing prose."""
    args = action.get("args") or {}
    unit = str(action.get("unit") or args.get("unit") or "units")
    entered = args.get("entered_as") or action.get("entered_as")
    before = action.get("before")
    after = action.get("after")

    if action.get("tool") == "__bulk__":
        targets = action.get("targets") or []
        return {
            "before": len(targets),
            "after": len(targets),
            "unit": "products",
            "entered_as": entered,
        }

    if before is None and after is None:
        if "qty_change" in args:
            # Callers that know live stock should fill before/after; this
            # fallback still gives the card a signed change to show.
            delta = int(args.get("qty_change") or 0)
            before = action.get("current_stock")
            after = (int(before) + delta) if before is not None else None
        elif "reorder_qty" in args:
            before = 0
            after = int(args.get("reorder_qty") or 0)
            unit = unit or "units"
        elif "actual_stock" in args:
            after = int(args.get("actual_stock") or 0)
        elif "new_threshold" in args:
            after = int(args.get("new_threshold") or 0)
            unit = "threshold"
        elif "qty" in args:
            after = int(args.get("qty") or 0)

    return {
        "before": before,
        "after": after,
        "unit": unit,
        "entered_as": entered,
    }


def attach_stock_preview(
    action: Dict[str, Any],
    *,
    before: Optional[int],
    after: Optional[int],
    unit: str = "units",
    entered_as: Optional[str] = None,
) -> Dict[str, Any]:
    stamped = dict(action)
    stamped["preview"] = {
        "before": before,
        "after": after,
        "unit": unit or "units",
        "entered_as": entered_as,
    }
    if before is not None:
        stamped["current_stock"] = before
    return stamped


def _firestore():
    """Shared client, or None when running offline."""
    if os.environ.get("OFFLINE_MODE") == "1":
        return None
    try:
        from inventory_db import db_firestore

        return db_firestore
    except Exception:
        return None


class PendingActionStore:
    def __init__(self, ttl_seconds: float = TTL_SECONDS):
        self.ttl = ttl_seconds
        self._lock = threading.RLock()
        self._store: Dict[str, Dict[str, Any]] = {}

    @staticmethod
    def _key(company_id: Optional[str], session_id: Optional[str]) -> str:
        cid = (company_id or "default").strip() or "default"
        sid = (session_id or "default").strip() or "default"
        return f"{cid}::{sid}"

    @staticmethod
    def _doc(client, company_id: str, session_id: str):
        safe = (session_id or "default").replace("/", "_")[:200]
        return (
            client.collection("companies")
            .document(company_id)
            .collection("ai_pending")
            .document(safe)
        )

    def _remote_put(self, company_id: str, session_id: str, action: Dict[str, Any]) -> None:
        client = _firestore()
        if client is None:
            return
        try:
            self._doc(client, company_id, session_id).set(
                {"action": action, "created_at": datetime.now(timezone.utc)}
            )
        except Exception as exc:
            print(f"[pending] could not persist action: {exc}")

    def _remote_get(self, company_id: str, session_id: str) -> Optional[Dict[str, Any]]:
        client = _firestore()
        if client is None:
            return None
        try:
            snap = self._doc(client, company_id, session_id).get()
            if not snap.exists:
                return None
            data = snap.to_dict() or {}
            created = data.get("created_at")
            if created is not None:
                if created.tzinfo is None:
                    created = created.replace(tzinfo=timezone.utc)
                if (datetime.now(timezone.utc) - created).total_seconds() > self.ttl:
                    self._remote_clear(company_id, session_id)
                    return None
            return data.get("action")
        except Exception as exc:
            print(f"[pending] could not read persisted action: {exc}")
            return None

    def _remote_clear(self, company_id: str, session_id: str) -> None:
        client = _firestore()
        if client is None:
            return
        try:
            self._doc(client, company_id, session_id).delete()
        except Exception as exc:
            print(f"[pending] could not clear persisted action: {exc}")

    def put(self, company_id: str, session_id: str, action: Dict[str, Any]) -> Dict[str, Any]:
        stamped = stamp_action(action, self.ttl)
        with self._lock:
            self._evict()
            self._store[self._key(company_id, session_id)] = {
                "action": stamped,
                "created_at": time.time(),
            }
        self._remote_put(company_id, session_id, stamped)
        return stamped

    def get(self, company_id: str, session_id: str) -> Optional[Dict[str, Any]]:
        key = self._key(company_id, session_id)
        with self._lock:
            entry = self._store.get(key)
            if entry and time.time() - entry["created_at"] <= self.ttl:
                action = entry["action"]
                if _expired(action):
                    del self._store[key]
                else:
                    return action
            if entry:
                del self._store[key]

        # Local miss: another instance may have served the preview.
        action = self._remote_get(company_id, session_id)
        if action is not None and _expired(action):
            self._remote_clear(company_id, session_id)
            return None
        if action is not None:
            with self._lock:
                self._store[key] = {"action": action, "created_at": time.time()}
        return action

    def _remote_pop(self, company_id: str, session_id: str) -> Optional[Dict[str, Any]]:
        """Atomically read and delete the remote pending action so only one instance executes it."""
        client = _firestore()
        if client is None:
            return None
        from firebase_admin import firestore

        ref = self._doc(client, company_id, session_id)

        @firestore.transactional
        def _txn(transaction):
            snap = ref.get(transaction=transaction)
            if not snap.exists:
                return None
            data = snap.to_dict() or {}
            transaction.delete(ref)
            created = data.get("created_at")
            if created is not None:
                if created.tzinfo is None:
                    created = created.replace(tzinfo=timezone.utc)
                if (datetime.now(timezone.utc) - created).total_seconds() > self.ttl:
                    return None
            return data.get("action")

        try:
            return _txn(client.transaction())
        except Exception as exc:
            print(f"[pending] could not claim persisted action: {exc}")
            return None

    def pop(self, company_id: str, session_id: str) -> Optional[Dict[str, Any]]:
        key = self._key(company_id, session_id)
        if _firestore() is not None:
            # Firestore transaction arbitrates across Cloud Run instances;
            # shortcut: if _remote_put failed, confirm returns None rather than
            # risking double-execution across instances.
            with self._lock:
                self._store.pop(key, None)
            return self._remote_pop(company_id, session_id)
        with self._lock:
            entry = self._store.pop(key, None)
        if not entry or time.time() - entry["created_at"] > self.ttl:
            return None
        action = entry["action"]
        return None if _expired(action) else action

    def clear(self, company_id: str, session_id: str) -> None:
        with self._lock:
            self._store.pop(self._key(company_id, session_id), None)
        self._remote_clear(company_id, session_id)

    def _evict(self) -> None:
        now = time.time()
        stale = [k for k, v in self._store.items() if now - v["created_at"] > self.ttl]
        for k in stale:
            del self._store[k]
        if len(self._store) > MAX_ENTRIES:
            oldest = sorted(self._store.items(), key=lambda kv: kv[1]["created_at"])
            for k, _ in oldest[: len(self._store) - MAX_ENTRIES]:
                del self._store[k]


def _expired(action: Optional[Dict[str, Any]]) -> bool:
    if not action:
        return True
    raw = action.get("expires_at")
    if not raw:
        return False
    try:
        when = datetime.fromisoformat(str(raw).replace("Z", "+00:00"))
        if when.tzinfo is None:
            when = when.replace(tzinfo=timezone.utc)
        return datetime.now(timezone.utc) > when
    except Exception:
        return False


pending_actions = PendingActionStore()
