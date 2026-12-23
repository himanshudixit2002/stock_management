"""A sentence as a point in space, where sentences that mean the same sit close.

One short call to Google for a sentence nobody has asked before, and none for one
somebody has. It is the only network call between a question and its meaning, so
it is never allowed to hold an answer up: it has a little over a second, and when
Google keeps failing it is left alone for a minute. ``None`` means "no opinion",
and whoever asked goes on without one.
"""

from __future__ import annotations

import math
import os
import threading
import time
from collections import OrderedDict
from typing import Any, Callable, List, Optional, Sequence

import llm as llm_factory

MODEL = os.environ.get("EMBED_MODEL", "gemini-embedding-001")
# The model packs the meaning into the first numbers; on 144 shop questions the
# first 256 of them recognise as many as all 768.
SIZE = 256
TIMEOUT_SECONDS = float(os.environ.get("EMBED_TIMEOUT_SECONDS", "1.5"))
_GIVE_UP_AFTER = 3
_REST_SECONDS = 60.0
_REMEMBERED = 5000

Embed = Callable[[str], Optional[Sequence[float]]]
_stand_in: Optional[Embed] = None
_client: Any = None
_known: "OrderedDict[str, List[float]]" = OrderedDict()
_lock = threading.Lock()
_failures = 0
_resting_until = 0.0


def set_embedder(fn: Optional[Embed]) -> None:
    """Install a stand-in for tests. Pass None to restore the real one."""
    global _stand_in, _failures, _resting_until
    with _lock:
        _stand_in = fn
        _known.clear()
        _failures, _resting_until = 0, 0.0


def unit(values: Sequence[float]) -> List[float]:
    length = math.sqrt(math.sumprod(values, values)) or 1.0
    return [v / length for v in values]


def _google() -> Any:
    """A signed-in session, kept: signing in takes longer than asking."""
    global _client
    if _client is None:
        import google.auth
        from google.auth.transport.requests import AuthorizedSession

        credentials, _ = google.auth.default(scopes=["https://www.googleapis.com/auth/cloud-platform"])
        _client = AuthorizedSession(credentials)
    return _client


def _ask_google(text: str) -> Sequence[float]:
    key = llm_factory._gemini_key()
    if key:
        import requests

        reply = requests.post(
            f"https://generativelanguage.googleapis.com/v1beta/models/{MODEL}:embedContent",
            headers={"x-goog-api-key": key},
            json={
                "content": {"parts": [{"text": text}]}, "taskType": "SEMANTIC_SIMILARITY", "outputDimensionality": 768,
            },
            timeout=TIMEOUT_SECONDS,
        )
        reply.raise_for_status()
        return reply.json()["embedding"]["values"]
    # https://docs.cloud.google.com/gemini/platform/reference/models/text-embeddings-api
    where = llm_factory.GCP_LOCATION
    reply = _google().post(
        f"https://{where}-aiplatform.googleapis.com/v1/projects/{llm_factory.GCP_PROJECT}/locations/{where}"
        f"/publishers/google/models/{MODEL}:predict",
        json={
            "instances": [{"content": text, "task_type": "SEMANTIC_SIMILARITY"}],
            "parameters": {"outputDimensionality": 768},
        },
        timeout=TIMEOUT_SECONDS,
    )
    reply.raise_for_status()
    return reply.json()["predictions"][0]["embeddings"]["values"]


def available() -> bool:
    """Whether asking is worth it right now."""
    if _stand_in is not None:
        return True
    if os.environ.get("OFFLINE_MODE") == "1" or os.environ.get("EMBEDDINGS") == "off":
        return False
    return time.monotonic() >= _resting_until


def vector(text: str) -> Optional[List[float]]:
    """[text] as [SIZE] numbers of length one, or None when it cannot be had."""
    global _failures, _resting_until
    key = " ".join((text or "").lower().split())[:300]
    if not key:
        return None
    with _lock:
        if key in _known:
            _known.move_to_end(key)
            return _known[key]
    if not available():
        return None
    try:
        raw = (_stand_in or _ask_google)(key)
        if not raw:
            return None
        found = unit(list(raw)[:SIZE])
    except Exception as exc:
        with _lock:
            _failures += 1
            if _failures >= _GIVE_UP_AFTER:
                _resting_until, _failures = time.monotonic() + _REST_SECONDS, 0
        print(f"[meaning] no embedding: {type(exc).__name__}: {str(exc)[:160]}")
        return None
    with _lock:
        _failures = 0
        _known[key] = found
        while len(_known) > _REMEMBERED:
            _known.popitem(last=False)
    return found
