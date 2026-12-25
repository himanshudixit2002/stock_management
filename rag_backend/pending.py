"""What waits for an answer: a card for a yes or no, or a question Nova asked.

Held here and looked up by who is talking, so a yes does exactly what the card said,
once. It is in the database as well: the yes may reach another machine than the one
that made the card.

What became of the last card is kept too. When the connection drops right after a yes,
the phone sends that yes again, and has to hear that it is done, not that it is too late.
"""

from __future__ import annotations

import re
import threading
import time
import uuid
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, Optional

import db
from hearing import plain
from memory import document_id

TTL_SECONDS = 600.0
MAX_ENTRIES = 2000

# Yes and no, as people say them. Hindi comes in many spellings, and Hindi script
# in one more; ``hearing.plain`` has already folded script and numbers.
_YES = frozenset(
    """
    yes yeah yep yup ya yah y yess ok okay okey okk k sure confirm confirmed proceed apply approve approved done correct
    right perfect haan han ha haa hn hanji haanji haji ji theek thik thek tik sahi bilkul bilkool pakka zaroor jarur chalega
    chalo karo kardo kariye kijiye absolutely definitely great good accha acha achha badhiya
    """.split()
)
# The whole line, in the languages next door: Marathi, Gujarati, Bengali, Tamil, Telugu, Kannada.
_YES_LINES = frozenset({"ho", "hoy", "hoi", "hyan", "ho chalel", "chalel", "barobar", "aama", "aamam", "amam", "sari", "seri", "avunu", "sare", "houdu", "haudu"})
# Neither yes nor no, but fine to say next to one.
_WITH_YES = frozenset(
    """
    it that this the do de dena dijiye kar karna please pls bhai boss hai h na naa sir madam yaar nova ab abhi jaldi to toh
    go ahead then now also and thanks thank you ho jaye jao hi haina well so us isko isse usko all bhaiya didi of course my
    for me i am with same ekdum yeh ye yah wahi wohi vahi
    """.split()
)
_NO = frozenset(
    """
    no nope nahi nahin nhi nai nahee cancel cancelled stop abort nevermind dont mat rehne rahne chhodo chodo chhod chod chhoro
    band ruk ruko rukko galat wrong skip leave
    """.split()
)
_NO_PHRASES = re.compile(
    r"^(?:bas(?: karo)?|(?:aur )?kuch nahi|nothing(?: else)?)$|\b(?:i m good|i am good|im good|never mind|forget it|do not|don t|jaane do|jane do|rehne do|rehne de|mat kar\w*|kar\w* mat|abhi nahi|not now)\b"
)
_WITH_NO = _WITH_YES | frozenset(
    """
    chahiye chaiye chahie karna karo kardo de dijiye arre are oh oops sorry thanks thank you ji it that wait hold on
    this yaar bas baad mein me later kuch bhi a chance way leave order
    """.split()
)
# "Haan" in the middle of something longer is not a yes to a card.
_MOST_WORDS = 7


def _tokens(text: str) -> list:
    return plain(text).split()


def is_cancellation(text: str) -> bool:
    """A no, with nothing in it that says what to do instead.

    "Nahi, tees" is a correction and "maggi nahi, parle g" is another: both
    start with a no, and dropping the card on either loses what was asked for.
    """
    if _NO_SIGN.match(text or ""):
        return True
    t = _tokens(text)
    if not t or len(t) > _MOST_WORDS or any(w.isdigit() for w in t) or re.search(r"[?？]", text or ""):
        return False
    # "Na ji" is a polite no. Behind a verb the same word only asks nicely: "kar
    # do na" is a yes.
    if not (_NO & set(t) or t[0] in ("na", "naa") or _NO_PHRASES.search(" ".join(t))):
        return False
    t = _NO_PHRASES.sub(" ", " ".join(t)).split()
    return all(w in _NO or w in _WITH_NO or w in _YES for w in t)


_HEARD = re.compile(r"^(?:ok(?:ay)? |achha |accha |acha )?(?:got it|i see|understood|noted|samajh (?:gaya|gayi|aa gaya|liya)|pata chal gaya)$")


def is_heard(text: str) -> bool:
    """"Got it" says that they have heard, and not that anything should be done."""
    return bool(_HEARD.match(" ".join(_tokens(text))))


# A thumb down beside "ok", and a line that asks.
_NOT_A_YES = re.compile(r"[?？]|[\U0001F44E\u274C\u2716\U0001F6AB\U0001F645\u270B]")
_NO_SIGN = re.compile(r"^[\s\ufe0f\U0001F3FB-\U0001F3FF]*[\U0001F44E\u274C\u2716\U0001F6AB\U0001F645][\s\ufe0f\U0001F3FB-\U0001F3FF]*$")
# These may only say that somebody has listened. "Accha" is said to every answer.
_MAYBE_A_YES = frozenset("ok okay okey okk k accha acha achha good great right correct sahi theek thik thek tik badhiya perfect done hmm".split())


def is_weak(text: str) -> bool:
    """Whether a yes is one of those that people also say to an answer: "accha", "ok", "good"."""
    t = _tokens(text)
    return bool(t) and all(w in _MAYBE_A_YES or w in _WITH_YES for w in t) and not re.search(r"\bkar (?:do|de|dijiye)\b|\bdo it\b|\bgo ahead\b", " ".join(t))


def is_confirmation(text: str) -> bool:
    """A yes, and only a yes.

    This is the last gate before stock moves, so every word has to belong to
    one. "Tees kar do" ends like a yes and is really "make it thirty"; reading
    only the ending applied the number that was being corrected.
    """
    t = _tokens(text)
    if not t or len(t) > _MOST_WORDS or _NOT_A_YES.search(text or "") or is_cancellation(text):
        return False
    said = set(t)
    if said & _NO:
        return False
    phrase = " ".join(t)
    if phrase in _YES_LINES:
        return True
    yes = bool(said & _YES) or bool(re.search(r"\b(?:do it|go ahead|kar (?:do|de|dena|dijiye)|ho jaye)\b", phrase))
    return yes and all(w in _YES or w in _WITH_YES for w in t)


def stamp_action(action: Dict[str, Any], ttl_seconds: float = TTL_SECONDS) -> Dict[str, Any]:
    """Attach backward-compatible confirm metadata to a pending action."""
    stamped = dict(action)
    stamped.setdefault("action_id", str(uuid.uuid4()))
    expires = datetime.now(timezone.utc) + timedelta(seconds=ttl_seconds)
    stamped.setdefault("expires_at", expires.isoformat())
    return stamped


class PendingActionStore:
    def __init__(self, ttl_seconds: float = TTL_SECONDS):
        self.ttl = ttl_seconds
        self._lock = threading.RLock()
        self._store: Dict[str, Dict[str, Any]] = {}
        self._done: Dict[str, Dict[str, Any]] = {}

    @staticmethod
    def _key(company_id: Optional[str], session_id: Optional[str]) -> str:
        cid = (company_id or "default").strip() or "default"
        sid = (session_id or "default").strip() or "default"
        return f"{cid}::{sid}"

    @staticmethod
    def _doc(client, company_id: str, session_id: str):
        return client.collection("companies").document(company_id).collection("ai_pending").document(document_id(session_id))

    def _remote_put(self, company_id: str, session_id: str, action: Dict[str, Any]) -> None:
        client = db.client()
        if client is None:
            return
        try:
            self._doc(client, company_id, session_id).set(
                {"action": action, "created_at": datetime.now(timezone.utc)}
            )
        except Exception as exc:
            print(f"[pending] could not persist action: {exc}")

    def _remote_get(self, company_id: str, session_id: str) -> Optional[Dict[str, Any]]:
        client = db.client()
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
        client = db.client()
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

    def _remote_pop_if_match(
        self, company_id: str, session_id: str, expected_action_id: Optional[str] = None
    ) -> tuple:
        """Atomically claim the remote pending action only when action_id matches."""
        client = db.client()
        if client is None:
            return ("missing", None)
        from firebase_admin import firestore

        ref = self._doc(client, company_id, session_id)
        wanted = (expected_action_id or "").strip()

        @firestore.transactional
        def _txn(transaction):
            snap = ref.get(transaction=transaction)
            if not snap.exists:
                return ("missing", None)
            data = snap.to_dict() or {}
            action = data.get("action")
            if not action:
                return ("missing", None)         # what is here says what was done, and stays
            expired = _expired(action)
            created = data.get("created_at")
            if not expired and created is not None:
                if created.tzinfo is None:
                    created = created.replace(tzinfo=timezone.utc)
                if (datetime.now(timezone.utc) - created).total_seconds() > self.ttl:
                    expired = True
            if expired:
                transaction.delete(ref)
                return ("missing", None)
            live_id = str((action or {}).get("action_id") or "")
            if wanted and live_id != wanted:
                return ("mismatch", action)
            # Not gone but begun: a second tap at the same moment has to know that.
            transaction.set(ref, {"done": {"action_id": live_id, "text": None}, "created_at": datetime.now(timezone.utc)})
            return ("claimed", action)

        try:
            return _txn(client.transaction())
        except Exception as exc:
            print(f"[pending] could not claim persisted action: {exc}")
            return ("missing", None)

    def pop_if_match(
        self, company_id: str, session_id: str, expected_action_id: Optional[str] = None
    ) -> tuple:
        """Return ``(status, action)`` where status is claimed|missing|mismatch."""
        key = self._key(company_id, session_id)
        wanted = (expected_action_id or "").strip()
        if db.client() is not None:
            # Firestore transaction arbitrates across Cloud Run instances;
            # shortcut: if _remote_put failed, confirm returns missing rather than
            # risking double-execution across instances.
            status, action = self._remote_pop_if_match(company_id, session_id, wanted)
            with self._lock:
                if status == "mismatch" and action is not None:
                    self._store[key] = {"action": action, "created_at": time.time()}
                else:
                    self._store.pop(key, None)
            return (status, action)
        with self._lock:
            entry = self._store.get(key)
            if not entry:
                return ("missing", None)
            action = entry["action"]
            if time.time() - entry["created_at"] > self.ttl or _expired(action):
                self._store.pop(key, None)
                return ("missing", None)
            live_id = str((action or {}).get("action_id") or "")
            if wanted and live_id != wanted:
                return ("mismatch", action)
            self._store.pop(key, None)
            self._done[key] = {"done": {"action_id": live_id, "text": None}, "created_at": time.time()}
            return ("claimed", action)

    def finished(self, company_id: str, session_id: str, action_id: str, reply: Dict[str, Any]) -> None:
        """Keeps what was said after the card [action_id] was carried out."""
        done = {"action_id": action_id, **reply}
        with self._lock:
            self._done[self._key(company_id, session_id)] = {"done": done, "created_at": time.time()}
            while len(self._done) > MAX_ENTRIES:
                self._done.pop(next(iter(self._done)))
        client = db.client()
        if client is None:
            return
        try:
            self._doc(client, company_id, session_id).set({"done": done, "created_at": datetime.now(timezone.utc)})
        except Exception as exc:
            print(f"[pending] could not keep what was done: {type(exc).__name__}")

    def done_before(self, company_id: str, session_id: str, action_id: str) -> Optional[Dict[str, Any]]:
        """What was said after [action_id] was carried out a moment ago, or None if it was not.

        Its ``text`` is None while it is still being done.
        """
        if not action_id:
            return None
        with self._lock:
            kept = self._done.get(self._key(company_id, session_id))
        found = kept["done"] if kept and time.time() - kept["created_at"] <= self.ttl else None
        client = db.client()
        if (found is None or found.get("action_id") != action_id or found.get("text") is None) and client is not None:
            try:
                snap = self._doc(client, company_id, session_id).get()
                found = (snap.to_dict() or {}).get("done") if snap.exists else None
            except Exception as exc:
                print(f"[pending] could not read what was done: {type(exc).__name__}")
        return found if found and found.get("action_id") == action_id else None

    def pop(self, company_id: str, session_id: str) -> Optional[Dict[str, Any]]:
        status, action = self.pop_if_match(company_id, session_id)
        return action if status == "claimed" else None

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
