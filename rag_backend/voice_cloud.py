"""A human-sounding Indian voice, for shops that turn it on.

A phone's own voice is free, instant and always there, and it sounds like a
phone. Google's Chirp 3 HD voices sound like a person. They cost money past a
monthly free allowance, so this is off until ``NOVA_CLOUD_VOICE`` is set, and
once on it stops by itself at ``NOVA_VOICE_MONTHLY_CHARS``. The app then goes
back to the phone's voice, which is also what it does whenever this is slow.

Setting it up (once per project)::

    gcloud services enable texttospeech.googleapis.com
    NOVA_CLOUD_VOICE=Sulafat ./deploy_backend.sh
"""

from __future__ import annotations

import base64
import hashlib
import os
import re
import threading
from collections import OrderedDict
from concurrent.futures import Future
from datetime import datetime, timezone
from typing import Any, Dict, Optional, Tuple

ENDPOINT = "https://texttospeech.googleapis.com/v1/text:synthesize"
LANGUAGES = {"hi-IN", "en-IN"}
MAX_TEXT = 400
# Google gives the first million characters of these voices away every month.
MONTHLY_CHARS = int(os.environ.get("NOVA_VOICE_MONTHLY_CHARS", "900000"))
TIMEOUT_SECONDS = float(os.environ.get("NOVA_VOICE_TIMEOUT", "4"))
SPEAKING_RATE = float(os.environ.get("NOVA_VOICE_RATE", "1.08"))
_VOICE_NAME = re.compile(r"^[A-Z][a-z]{2,20}$")

_lock = threading.Lock()
_clips: "OrderedDict[str, bytes]" = OrderedDict()
_MAX_CLIPS = 400
_used: Dict[str, int] = {}
_session: Any = None
# Lines being made right now, so asking twice waits for the first.
_making: Dict[str, "Future[Tuple[Optional[bytes], str]]"] = {}


def voice() -> str:
    """The voice's name, or "" while the feature is off."""
    name = (os.environ.get("NOVA_CLOUD_VOICE") or "").strip()
    return name if _VOICE_NAME.match(name) else ""


def enabled() -> bool:
    return bool(voice())


def _month() -> str:
    return datetime.now(timezone.utc).strftime("%Y%m")


def _counter():
    """This month's count, shared by every instance. None when running offline."""
    if os.environ.get("OFFLINE_MODE") == "1":
        return None
    try:
        from inventory_db import db_firestore

        return db_firestore.collection("system").document(f"nova_voice_{_month()}") if db_firestore else None
    except Exception:
        return None


def used_this_month() -> int:
    month = _month()
    if month not in _used:
        doc, count = _counter(), 0
        if doc is not None:
            try:
                snap = doc.get(timeout=2)
                count = int((snap.to_dict() or {}).get("chars") or 0) if snap.exists else 0
            except Exception as exc:
                print(f"[voice] could not read this month's use: {exc}")
        with _lock:
            _used.setdefault(month, count)
    return _used[month]


def _count(chars: int) -> None:
    month = _month()
    with _lock:
        _used[month] = _used.get(month, 0) + chars
    doc = _counter()
    if doc is None:
        return

    def save() -> None:
        try:
            from google.cloud import firestore

            doc.set({"chars": firestore.Increment(chars)}, merge=True)
        except Exception as exc:
            print(f"[voice] could not save this month's use: {exc}")

    threading.Thread(target=save, daemon=True).start()


def _post(body: Dict[str, Any]) -> bytes:
    """One synthesis call, as the service account. Split out so tests need no network."""
    global _session
    if _session is None:
        import google.auth
        from google.auth.transport.requests import AuthorizedSession

        credentials, _ = google.auth.default(scopes=["https://www.googleapis.com/auth/cloud-platform"])
        _session = AuthorizedSession(credentials)
    reply = _session.post(ENDPOINT, json=body, timeout=TIMEOUT_SECONDS)
    reply.raise_for_status()
    return base64.b64decode(reply.json()["audioContent"])


def ahead(speech: Optional[Dict[str, str]]) -> None:
    """Starts on a line that is about to be asked for.

    The app only knows what to ask for once it has the answer. By then this is a
    round trip further along.
    """
    if speech and enabled():
        threading.Thread(target=say, args=(speech.get("text") or "", speech.get("lang") or ""), daemon=True).start()


def say(text: str, lang: str) -> Tuple[Optional[bytes], str]:
    """(mp3, "") or (None, why not)."""
    name = voice()
    said = " ".join((text or "").split())
    if not name:
        return None, "off"
    if not said or len(said) > MAX_TEXT or lang not in LANGUAGES:
        return None, "unsupported"
    key = hashlib.sha256(f"{name}|{lang}|{SPEAKING_RATE}|{said}".encode("utf-8")).hexdigest()
    with _lock:
        clip = _clips.get(key)
        if clip is not None:
            _clips.move_to_end(key)
            return clip, ""
    if used_this_month() + len(said) > MONTHLY_CHARS:
        return None, "monthly limit reached"
    with _lock:
        being_made = _making.get(key)
        if being_made is None:
            _making[key] = mine = Future()
    if being_made is not None:
        try:
            return being_made.result(timeout=TIMEOUT_SECONDS)
        except Exception:
            return None, "unavailable"
    result: Tuple[Optional[bytes], str] = (None, "unavailable")
    try:
        result = _make(key, name, said, lang)
    finally:
        with _lock:
            _making.pop(key, None)
        mine.set_result(result)
    return result


def _make(key: str, name: str, said: str, lang: str) -> Tuple[Optional[bytes], str]:
    try:
        clip = _post({
            "input": {"text": said},
            "voice": {"languageCode": lang, "name": f"{lang}-Chirp3-HD-{name}"},
            "audioConfig": {"audioEncoding": "MP3", "speakingRate": SPEAKING_RATE},
        })
    except Exception as exc:
        print(f"[voice] synthesis failed: {exc}")
        return None, "unavailable"
    _count(len(said))
    with _lock:
        _clips[key] = clip
        while len(_clips) > _MAX_CLIPS:
            _clips.popitem(last=False)
    return clip, ""
