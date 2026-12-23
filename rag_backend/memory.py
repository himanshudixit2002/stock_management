"""Per-session conversation memory for Nova.

Pending actions already survive a Cloud Run hop because they are keyed by
``(company_id, session_id)`` and mirrored to Firestore. Follow-ups need the
same treatment: "order 20 more of that" is only safe if *that* still means
the SKU this session last looked at, and never a SKU from another workspace.

Memory is therefore:

* keyed by ``(company_id, session_id)`` — never by company alone;
* mirrored to ``companies/{cid}/ai_sessions/{sid}`` the same way pending
  actions are mirrored to ``ai_pending``;
* read and written only with the verified ``principal.company_id``.

Pronouns resolve to ``focus_skus[0]`` when that focus is unambiguous. A list
answer with several products and no later single-SKU turn is ambiguous, and
the assistant asks rather than guessing.
"""

from __future__ import annotations

import os
import re
import threading
import time
from dataclasses import dataclass, field
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional

TTL_SECONDS = 1800.0
MAX_ENTRIES = 4000
MAX_FOCUS = 8
MAX_NUDGES = 6

# Hinglish pronouns always refer back to the focused item.
_HINGLISH_PRONOUN_RE = re.compile(
    r"\b(uska|uski|uske|iska|iski|iske|wahi|wohi)\b",
    re.IGNORECASE,
)

# English "it"/"that" only when occupying an anaphoric slot — avoids rewriting
# relative clauses ("items that are low stock", "Milk that just arrived") or
# dummy subjects ("is it possible to export?").
_ENGLISH_ANAPHORA_RE = re.compile(
    r"(?:\b(?:of|for|about|on|to|from)\s+(?P<prep>it|that)\b)"
    r"|(?:\b(?:add|deduct|remove|reduce|increase|restock|order|reorder|transfer|"
    r"move|audit|buy|sell|check|show|get|make|change|set|update|edit)\s+"
    r"(?:\d+\s+(?:more\s+|units?\s+|pcs\s+|boxes?\s+)?)?(?P<verb>it|that)\b)"
    r"|(?:\b(?:is|was|does|has|will)\s+(?P<subj>it|that)\s+"
    r"(?:in stock|worth|priced|left|available|low|expiring|expired|selling)\b)",
    re.IGNORECASE,
)


def _find_anaphoric_span(question: str) -> Optional[tuple]:
    text = question or ""
    hi = _HINGLISH_PRONOUN_RE.search(text)
    if hi:
        return hi.span()
    en = _ENGLISH_ANAPHORA_RE.search(text)
    if en:
        for group_name in ("prep", "verb", "subj"):
            if en.group(group_name):
                return en.span(group_name)
    return None


def _norm(text: str) -> str:
    return " ".join((text or "").lower().split())


def has_pronoun(question: str) -> bool:
    return _find_anaphoric_span(question) is not None


def _firestore():
    if os.environ.get("OFFLINE_MODE") == "1":
        return None
    try:
        from inventory_db import db_firestore

        return db_firestore
    except Exception:
        return None


@dataclass
class SessionState:
    """What one conversation currently has in view."""

    company_id: str
    session_id: str
    focus_skus: List[str] = field(default_factory=list)
    last_intent: str = ""
    last_list: List[Dict[str, Any]] = field(default_factory=list)
    language: str = "english"
    nudges_shown: List[str] = field(default_factory=list)
    # What a bare "haan" would mean right now, and what was offered lately.
    offer: str = ""
    offered: List[str] = field(default_factory=list)
    # Whose account was last talked about, for "yaad dila do".
    customer: str = ""
    turn: int = 0
    updated_at: float = field(default_factory=time.time)

    def to_dict(self) -> Dict[str, Any]:
        return {
            "company_id": self.company_id,
            "session_id": self.session_id,
            "focus_skus": list(self.focus_skus),
            "last_intent": self.last_intent,
            "last_list": list(self.last_list),
            "language": self.language,
            "nudges_shown": list(self.nudges_shown),
            "offer": self.offer,
            "offered": list(self.offered),
            "customer": self.customer,
            "turn": self.turn,
        }

    @classmethod
    def from_dict(cls, company_id: str, session_id: str, raw: Dict[str, Any]) -> "SessionState":
        return cls(
            company_id=company_id,
            session_id=session_id,
            focus_skus=[str(s) for s in (raw.get("focus_skus") or []) if s],
            last_intent=str(raw.get("last_intent") or ""),
            last_list=[dict(r) for r in (raw.get("last_list") or []) if isinstance(r, dict)],
            language=str(raw.get("language") or "english"),
            nudges_shown=[str(s) for s in (raw.get("nudges_shown") or []) if s],
            offer=str(raw.get("offer") or ""),
            offered=[str(s) for s in (raw.get("offered") or []) if s],
            customer=str(raw.get("customer") or ""),
            turn=int(raw.get("turn") or 0),
        )

    def focus_product(self, facts: Any) -> Optional[Any]:
        if not self.focus_skus or facts is None:
            return None
        key = self.focus_skus[0]
        return facts.lookup(key) or facts.by_id(key) or facts.by_barcode(key)

    def recently_nudged(self, kind: str) -> bool:
        """True when this nudge kind already fired in a recent turn."""
        if not kind:
            return False
        return kind in self.nudges_shown[-2:]


class SessionMemoryStore:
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
    def _ids(company_id: Optional[str], session_id: Optional[str]) -> tuple:
        cid = (company_id or "default").strip() or "default"
        sid = (session_id or "default").strip() or "default"
        return cid, sid

    @staticmethod
    def _doc(client, company_id: str, session_id: str):
        raw = (session_id or "default").strip() or "default"
        safe = raw.replace("/", "_")[:200]
        if ".." in raw or safe.startswith("__") or len(raw) > 200:
            import hashlib
            safe = "s_" + hashlib.sha256(raw.encode("utf-8")).hexdigest()[:40]
        return (
            client.collection("companies")
            .document(company_id)
            .collection("ai_sessions")
            .document(safe)
        )

    def _remote_put(self, state: SessionState) -> None:
        client = _firestore()
        if client is None:
            return
        try:
            self._doc(client, state.company_id, state.session_id).set(
                {"memory": state.to_dict(), "updated_at": datetime.now(timezone.utc)}
            )
        except Exception as exc:
            print(f"[memory] could not persist session: {exc}")

    def _remote_get(self, company_id: str, session_id: str) -> Optional[SessionState]:
        client = _firestore()
        if client is None:
            return None
        try:
            snap = self._doc(client, company_id, session_id).get()
            if not snap.exists:
                return None
            data = snap.to_dict() or {}
            updated = data.get("updated_at")
            if updated is not None:
                if updated.tzinfo is None:
                    updated = updated.replace(tzinfo=timezone.utc)
                if (datetime.now(timezone.utc) - updated).total_seconds() > self.ttl:
                    self._remote_clear(company_id, session_id)
                    return None
            raw = data.get("memory") or {}
            return SessionState.from_dict(company_id, session_id, raw)
        except Exception as exc:
            print(f"[memory] could not read session: {exc}")
            return None

    def _remote_clear(self, company_id: str, session_id: str) -> None:
        client = _firestore()
        if client is None:
            return
        try:
            self._doc(client, company_id, session_id).delete()
        except Exception as exc:
            print(f"[memory] could not clear session: {exc}")

    def get(self, company_id: str, session_id: str) -> SessionState:
        cid, sid = self._ids(company_id, session_id)
        key = self._key(cid, sid)
        with self._lock:
            entry = self._store.get(key)
            if entry and time.time() - entry["updated_at"] <= self.ttl:
                return SessionState.from_dict(cid, sid, entry["memory"])
            if entry:
                del self._store[key]

        remote = self._remote_get(cid, sid)
        if remote is not None:
            with self._lock:
                self._store[key] = {"memory": remote.to_dict(), "updated_at": time.time()}
            return remote
        return SessionState(company_id=cid, session_id=sid)

    def put(self, state: SessionState) -> None:
        cid, sid = self._ids(state.company_id, state.session_id)
        state.company_id = cid
        state.session_id = sid
        state.updated_at = time.time()
        with self._lock:
            self._evict()
            self._store[self._key(cid, sid)] = {
                "memory": state.to_dict(),
                "updated_at": state.updated_at,
            }
        self._remote_put(state)

    def clear(self, company_id: str, session_id: str) -> None:
        cid, sid = self._ids(company_id, session_id)
        with self._lock:
            self._store.pop(self._key(cid, sid), None)
        self._remote_clear(cid, sid)

    def _evict(self) -> None:
        now = time.time()
        stale = [k for k, v in self._store.items() if now - v["updated_at"] > self.ttl]
        for k in stale:
            del self._store[k]
        if len(self._store) > MAX_ENTRIES:
            oldest = sorted(self._store.items(), key=lambda kv: kv[1]["updated_at"])
            for k, _ in oldest[: len(self._store) - MAX_ENTRIES]:
                del self._store[k]


session_memory = SessionMemoryStore()


def _sku_of(product: Any) -> str:
    return str(getattr(product, "barcode", "") or getattr(product, "id", "") or "")


def _push_focus(state: SessionState, sku: str) -> None:
    sku = (sku or "").strip()
    if not sku:
        return
    rest = [s for s in state.focus_skus if s != sku]
    state.focus_skus = [sku] + rest[: MAX_FOCUS - 1]


def names_a_product(question: str, facts: Any) -> bool:
    """True when the question already identifies a catalog product."""
    if facts is None or not (question or "").strip():
        return False
    try:
        from resolver import resolver_for

        resolution = resolver_for(facts).resolve(question, limit=3)
        return resolution.status == "resolved"
    except Exception:
        return False


def resolve_pronoun(question: str, memory: SessionState, facts: Any) -> Dict[str, Any]:
    """Decide what a pronoun follow-up refers to.

    Returns ``{"status": "none"|"resolved"|"ambiguous"|"unresolved", ...}``.
    """
    if not has_pronoun(question):
        return {"status": "none"}
    # "no, cancel that" is a cancellation, not a product lookup. Rewriting it
    # would turn a drop of the preview into a search for a SKU named Cancel.
    try:
        from pending import is_cancellation, is_confirmation, is_preview_edit

        if is_cancellation(question) or is_confirmation(question) or is_preview_edit(question):
            return {"status": "none"}
    except Exception:
        pass
    if names_a_product(question, facts):
        return {"status": "none"}

    product = memory.focus_product(facts)
    listed = memory.last_list or []
    # A list of several products, with no later single-SKU turn that would
    # have pushed one barcode to the front, is not a safe "that".
    if product is None:
        if len(listed) > 1:
            return {
                "status": "ambiguous",
                "options": listed[:8],
            }
        if len(listed) == 1:
            only = listed[0]
            key = str(only.get("barcode") or only.get("id") or "")
            product = facts.lookup(key) if facts is not None and key else None
        if product is None:
            return {"status": "unresolved"}

    # Focus exists, but the last thing shown was a multi-row list and that
    # list's first row is not the current focus — ask.
    if len(listed) > 1 and memory.last_intent in {"ANALYTICS", "list"}:
        focus = memory.focus_skus[0] if memory.focus_skus else ""
        listed_keys = {
            str(r.get("barcode") or r.get("id") or "") for r in listed
        }
        # After a list, focus is only trustworthy if a later single-product
        # turn moved one SKU to the front. last_intent stays ANALYTICS for
        # both a list and a lookup, so also require that the last list is
        # exactly the focused product.
        if focus not in listed_keys or len(listed_keys) > 1:
            # If the most recent turn was a single-product lookup, last_list
            # is cleared by observe(). A remaining multi list means the last
            # content turn was the list itself.
            if memory.last_list and len(memory.last_list) > 1:
                return {"status": "ambiguous", "options": listed[:8]}

    return {"status": "resolved", "product": product}


def rewrite_with_product(question: str, product: Any) -> str:
    """Replace the anaphoric pronoun with the product name so existing parsers work."""
    name = getattr(product, "name", "") or ""
    if not name:
        return question
    span = _find_anaphoric_span(question)
    if span is None:
        return question
    start, end = span
    return question[:start] + name + question[end:]


def clarification_text(options: List[Dict[str, Any]], hinglish: bool = False) -> str:
    names = [str(o.get("name") or o.get("barcode") or "item") for o in options[:6]]
    listed = ", ".join(f"**{n}**" for n in names) if names else "those products"
    if hinglish:
        return (
            f"Kaunsa product? Abhi list mein {listed} hain — naam bolo, "
            f"phir main uska number nikaal dungi."
        )
    return (
        f"Which product do you mean? The last list had {listed}. "
        f"Name one and I'll take it from there."
    )


def unresolved_text(hinglish: bool = False) -> str:
    if hinglish:
        return (
            "Kaunsa product? Pehle naam bolo — jaise *Fresh Apples ka stock* — "
            "phir *uska price* pooch sakte ho."
        )
    return (
        "Which product do you mean? Ask about one first — for example "
        "*how many Fresh Apples do I have* — then a follow-up like "
        "*order 20 more of that* will know which SKU you mean."
    )


def observe_turn(
    memory: SessionState,
    state: Dict[str, Any],
    question: str,
    facts: Any,
) -> SessionState:
    """Update session memory from a finished turn."""
    import language

    memory.turn += 1
    memory.last_intent = str(state.get("intent") or memory.last_intent or "")
    memory.language = language.detect(question)
    memory.offer = str(state.get("offer") or "")
    if memory.offer:
        memory.offered = [*memory.offered, memory.offer][-3:]
    asked = [
        name
        for query in getattr(state.get("plan"), "queries", None) or []
        for name in (getattr(query, "scopes", None) or {}).get("customer") or []
    ]
    named = str(((state.get("pending_action") or {}).get("args") or {}).get("customer") or "")
    if named or asked:
        # Two people at once is nobody in particular.
        memory.customer = named or (asked[0] if len(set(asked)) == 1 else "")

    kind = state.get("response_kind") or ""
    pending = state.get("pending_action") or {}
    items = state.get("items") or []

    if pending.get("barcode"):
        _push_focus(memory, str(pending.get("barcode")))
        memory.last_list = []
    elif kind == "product_detail":
        product = None
        if facts is not None:
            try:
                from resolver import resolver_for

                resolution = resolver_for(facts).resolve(question, limit=3)
                if resolution.status == "resolved":
                    product = resolution.product
            except Exception:
                product = None
        if product is None and memory.focus_skus:
            product = memory.focus_product(facts)
        if product is not None:
            _push_focus(memory, _sku_of(product))
            memory.last_list = []
    elif items:
        rows = [dict(r) for r in items if isinstance(r, dict)]
        memory.last_list = rows[:20]
        if len(rows) == 1:
            _push_focus(memory, str(rows[0].get("barcode") or rows[0].get("id") or ""))
        elif len(rows) > 1:
            # A list does not pick a winner. Keep previous focus only if it
            # was already a single SKU from an earlier lookup; otherwise clear
            # so a later "that" asks.
            if memory.last_intent == "ANALYTICS" and kind in {"report", "prose"}:
                # Leave focus as-is only when this list is a follow-up about
                # the already focused SKU. A fresh list replaces focus.
                barcodes = [str(r.get("barcode") or "") for r in rows]
                if not memory.focus_skus or memory.focus_skus[0] not in barcodes:
                    memory.focus_skus = []
                elif len(barcodes) > 1:
                    memory.focus_skus = []
    elif kind == "executed":
        executed = state.get("executed_actions") or []
        if executed:
            result = (executed[0] or {}).get("result") or {}
            sku = str(result.get("barcode") or pending.get("barcode") or "")
            if sku:
                _push_focus(memory, sku)
                memory.last_list = []

    nudge_kind = state.get("nudge_kind")
    if nudge_kind:
        memory.nudges_shown = (memory.nudges_shown + [str(nudge_kind)])[-MAX_NUDGES:]

    return memory
