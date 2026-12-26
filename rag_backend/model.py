"""The one door to Google's Gemini.

Everything here that asks a model goes through this file: what a message means,
advice in words, a supplier's bill, a shelf, the setup talk. It is a plain web
call. The frameworks that used to stand in between were most of what the server
had to load before it could say anything.

* **The model can be gone or busy.** Google switched one off, refused an account for
  a day, and refuses when too much is asked in a minute. The next name in ``SPARES``
  is tried, which has an allowance of its own. After a few failures in a row
  everything is left alone for a minute, so that nobody waits for nothing.
* **What it costs is counted**, by what it was asked for, and for the device that asked.
  One that has used its month's worth is told ``used_up``, and one for whom it was switched
  off is told ``off``. See ``spending.py``.

Tests put their own answers in with ``stand_in``; nothing here then goes out. A server that
is run by hand does not ask Google either: ``practice.py`` answers, unless ``AI_REAL=1``.
"""

from __future__ import annotations

import asyncio
import json
import os
import re
import threading
import time
from dataclasses import dataclass, field
from typing import Any, AsyncIterator, Callable, Dict, List, Optional, Sequence, Tuple

import httpx

import practice
import spending

PROJECT = os.environ.get("GCP_PROJECT", "stockmanagement-27af8")
LOCATION = os.environ.get("GCP_LOCATION", "asia-south1")

# Reads, answers and looks at photos. Quick and cheap, and served from Mumbai.
QUICK = os.environ.get("AGENT_MODEL", "gemini-3.5-flash-lite")
# Asked only when the quick one could not make sense of something.
STRONG = os.environ.get("HEAVY_MODEL", "gemini-3.5-flash")
SPARES = tuple(
    name.strip()
    for name in os.environ.get("MODEL_FALLBACKS", "gemini-3.5-flash,gemini-2.5-flash").split(",")
    if name.strip()
)

TIMEOUT_SECONDS = float(os.environ.get("LLM_TIMEOUT_SECONDS", "25"))
GIVE_UP_AFTER = 3
REST_SECONDS = float(os.environ.get("LLM_REST_SECONDS", "60"))

Part = Dict[str, Any]
# (purpose, system, parts, schema) -> what the model would have written
StandIn = Callable[[str, str, List[Part], Optional[Dict[str, Any]]], str]


class ModelError(Exception):
    """``code``: rate_limited | timeout | unavailable | unreadable | used_up | off | practice."""

    def __init__(self, code: str, detail: str = ""):
        super().__init__(f"{code}: {detail}" if detail else code)
        self.code = code


@dataclass
class Usage:
    calls: Dict[str, int] = field(default_factory=dict)
    tokens_in: Dict[str, int] = field(default_factory=dict)
    tokens_out: Dict[str, int] = field(default_factory=dict)
    _lock: threading.Lock = field(default_factory=threading.Lock, repr=False)

    def add(self, purpose: str, meta: Dict[str, Any]) -> None:
        with self._lock:
            self.calls[purpose] = self.calls.get(purpose, 0) + 1
            self.tokens_in[purpose] = self.tokens_in.get(purpose, 0) + int(meta.get("promptTokenCount") or 0)
            out = int(meta.get("candidatesTokenCount") or 0) + int(meta.get("thoughtsTokenCount") or 0)
            self.tokens_out[purpose] = self.tokens_out.get(purpose, 0) + out

    def totals(self) -> Dict[str, int]:
        with self._lock:
            return {
                "calls": sum(self.calls.values()),
                "input_tokens": sum(self.tokens_in.values()),
                "output_tokens": sum(self.tokens_out.values()),
            }


usage = Usage()

_lock = threading.Lock()
_stand_in: Optional[StandIn] = None
_failed_in_a_row = 0
_resting_until = 0.0
last_error = ""
# Names Google said it does not have. Asking for one again only costs time.
_gone: set = set()


def stand_in(fn: Optional[StandIn]) -> None:
    """Answer with [fn] instead of Google. None goes back to Google."""
    global _stand_in, _failed_in_a_row, _resting_until, last_error
    with _lock:
        _stand_in = fn
        _failed_in_a_row, _resting_until, last_error = 0, 0.0, ""
        _gone.clear()


# ---------------------------------------------------------------------------
# Whether it is worth asking
# ---------------------------------------------------------------------------


def _key() -> str:
    key = (os.environ.get("GEMINI_API_KEY") or os.environ.get("GOOGLE_API_KEY") or "").strip()
    return key if len(key) >= 20 and not key.lower().startswith("your_") else ""


def available() -> bool:
    if _stand_in is not None:
        return time.monotonic() >= _resting_until
    if practice.on():
        return True
    if os.environ.get("OFFLINE_MODE") == "1" and not _key():
        return False
    return time.monotonic() >= _resting_until


def _failed(why: str) -> None:
    global _failed_in_a_row, _resting_until, last_error
    with _lock:
        last_error = why[:200]
        _failed_in_a_row += 1
        if _failed_in_a_row >= GIVE_UP_AFTER:
            _resting_until, _failed_in_a_row = time.monotonic() + REST_SECONDS, 0
            print(f"[model] resting for {REST_SECONDS:.0f}s: {last_error}")


def _worked() -> None:
    global _failed_in_a_row, _resting_until, last_error
    with _lock:
        _failed_in_a_row, _resting_until, last_error = 0, 0.0, ""


def health() -> Dict[str, Any]:
    return {
        "provider": "practice" if practice.on() else "gemini-api" if _key() else "vertex",
        "models": {"quick": QUICK, "strong": STRONG},
        "answering": time.monotonic() >= _resting_until and not last_error,
    }


# ---------------------------------------------------------------------------
# Asking
# ---------------------------------------------------------------------------

_credentials: Any = None
_token_lock = threading.Lock()
_client: Optional[httpx.Client] = None
_async_clients: Dict[int, httpx.AsyncClient] = {}


def _bearer() -> str:
    """The server's own pass, renewed a little before it runs out."""
    global _credentials
    import google.auth
    import google.auth.exceptions
    from google.auth.transport.requests import Request

    with _token_lock:
        try:
            if _credentials is None:
                _credentials, _ = google.auth.default(scopes=["https://www.googleapis.com/auth/cloud-platform"])
            if not _credentials.valid:
                _credentials.refresh(Request())
        except google.auth.exceptions.GoogleAuthError as exc:
            # Not being let in is one more way of not getting an answer.
            raise httpx.ConnectError(f"sign-in: {type(exc).__name__}") from exc
        return str(_credentials.token)


def _where(model: str, stream: bool, verb: str = "") -> Tuple[str, Dict[str, str]]:
    if practice.on():
        raise RuntimeError("Practising never asks Google.")
    verb = verb or ("streamGenerateContent?alt=sse" if stream else "generateContent")
    key = _key()
    if key:
        return f"https://generativelanguage.googleapis.com/v1beta/models/{model}:{verb}", {"x-goog-api-key": key}
    host = "aiplatform.googleapis.com" if LOCATION == "global" else f"{LOCATION}-aiplatform.googleapis.com"
    return (
        f"https://{host}/v1/projects/{PROJECT}/locations/{LOCATION}/publishers/google/models/{model}:{verb}",
        {"Authorization": f"Bearer {_bearer()}"},
    )


def image(data_base64: str, mime: str, detail: str = "") -> Part:
    """A picture, sound or PDF. [detail] is low, medium or high: what a picture costs."""
    part: Part = {"inlineData": {"mimeType": mime, "data": data_base64}}
    if detail:
        part["mediaResolution"] = {"level": f"MEDIA_RESOLUTION_{detail.upper()}"}
    return part


def _body(system: str, contents: List[Dict[str, Any]], schema: Optional[Dict[str, Any]], model: str,
          max_tokens: int, temperature: float) -> Dict[str, Any]:
    config: Dict[str, Any] = {"temperature": temperature, "maxOutputTokens": max_tokens}
    if schema is not None:
        config["responseMimeType"] = "application/json"
        config["responseSchema"] = schema
    if model.startswith("gemini-2.5-flash"):
        config["thinkingConfig"] = {"thinkingBudget": 0}
    elif model.startswith("gemini-3") and "lite" not in model:
        # The figures are checked afterwards. Thinking longer is only silence.
        config["thinkingConfig"] = {"thinkingLevel": "LOW"}
    return {"systemInstruction": {"parts": [{"text": system}]}, "contents": contents, "generationConfig": config}


def _contents(parts: Sequence[Part], talk: Sequence[Tuple[str, str]]) -> List[Dict[str, Any]]:
    turns = [{"role": "user" if mine else "model", "parts": [{"text": text}]} for mine, text in talk if text]
    return [*turns, {"role": "user", "parts": list(parts)}]


def _text_of(reply: Dict[str, Any]) -> str:
    candidates = reply.get("candidates") or [{}]
    parts = ((candidates[0] or {}).get("content") or {}).get("parts") or []
    return "".join(str(p.get("text") or "") for p in parts if not p.get("thought"))


def _error(status: int, body: str) -> ModelError:
    if status == 429:
        return ModelError("rate_limited", body[:160])
    if status in (408, 504):
        return ModelError("timeout", body[:160])
    return ModelError("unavailable", f"{status} {body[:160]}")


def _names(model: str) -> List[str]:
    wanted = [model, *(s for s in SPARES if s != model)]
    return [n for n in wanted if n not in _gone] or [model]


def _read_error(name: str, status: int, body: str) -> ModelError:
    if status == 404:
        _gone.add(name)
        print(f"[model] Google has no {name} here")
    return _error(status, body)


def _within_limit(purpose: str) -> None:
    why = spending.stopped(purpose)
    if why:
        raise ModelError(why)


def _practised(purpose: str, parts: Sequence[Part]) -> str:
    """An answer that costs nothing. It is counted as if it had, where there is a limit to try out."""
    text = practice.reply(purpose, parts)
    if text is None:
        raise ModelError("practice", purpose)
    meta = {"promptTokenCount": spending.unseen([{"parts": list(parts)}], 0, 0)["promptTokenCount"], "candidatesTokenCount": len(text) // 4}
    usage.add(purpose, meta)
    spending.count(QUICK, meta)
    return text


def ask(purpose: str, system: str, parts: Sequence[Part], *, schema: Optional[Dict[str, Any]] = None,
        model: str = "", timeout: float = 0, max_tokens: int = 2048, temperature: float = 0.0) -> str:
    """What the model wrote, from a thread. Raises [ModelError]."""
    global _client
    _within_limit(purpose)
    if _stand_in is not None:
        return _from_stand_in(purpose, system, parts, schema)
    if practice.on():
        return _practised(purpose, parts)
    if not available():
        raise ModelError("unavailable", "resting" if _resting_until else "no model here")
    if _client is None:
        _client = httpx.Client(timeout=TIMEOUT_SECONDS)
    trouble: Optional[ModelError] = None
    for name in _names(model or QUICK):
        body, since = _body(system, _contents(parts, ()), schema, name, max_tokens, temperature), time.monotonic()
        try:
            url, headers = _where(name, False)
            reply = _client.post(url, headers=headers, json=body, timeout=timeout or TIMEOUT_SECONDS)
        except httpx.TimeoutException as exc:
            # Whoever asked has waited long enough; a second model is a second wait.
            _failed(f"{name} timed out")
            _count_unseen(name, exc, body, since, max_tokens)
            raise ModelError("timeout", name) from exc
        except httpx.HTTPError as exc:
            _count_unseen(name, exc, body, since, max_tokens)
            trouble = ModelError("unavailable", type(exc).__name__)
            continue
        if reply.status_code != 200:
            trouble = _read_error(name, reply.status_code, reply.text)
            continue
        text = _finish(purpose, name, reply)
        if text is not None:
            return text
        trouble = ModelError("unavailable", f"{name}: not an answer")
    _failed(str(trouble))
    raise trouble or ModelError("unavailable")


def size(parts: Sequence[Part]) -> int:
    """How many tokens [parts] are. Google counts them for nothing. Raises [ModelError] when nobody can say."""
    if _stand_in is not None:
        return 0
    if practice.on():
        return practice.size(parts)
    if not available():
        raise ModelError("unavailable", "no model here")
    try:
        url, headers = _where(QUICK, False, "countTokens")
        reply = httpx.post(url, headers=headers, json={"contents": _contents(parts, ())}, timeout=8)
        return int(reply.json()["totalTokens"])
    except (httpx.HTTPError, ValueError, KeyError, TypeError) as exc:
        raise ModelError("unavailable", f"not counted: {type(exc).__name__}") from exc


async def ask_async(purpose: str, system: str, parts: Sequence[Part], *, schema: Optional[Dict[str, Any]] = None,
                    model: str = "", timeout: float = 0, max_tokens: int = 1024, temperature: float = 0.0,
                    talk: Sequence[Tuple[str, str]] = ()) -> str:
    """The same without a thread. Raises [ModelError]."""
    await asyncio.to_thread(_within_limit, purpose)
    if _stand_in is not None:
        await asyncio.sleep(0)
        return _from_stand_in(purpose, system, parts, schema)
    if practice.on():
        return await asyncio.to_thread(_practised, purpose, parts)
    if not available():
        raise ModelError("unavailable", "resting" if _resting_until else "no model here")
    trouble: Optional[ModelError] = None
    for name in _names(model or QUICK):
        body, since = _body(system, _contents(parts, talk), schema, name, max_tokens, temperature), time.monotonic()
        try:
            url, headers = await asyncio.to_thread(_where, name, False)
            reply = await _async_client().post(url, headers=headers, json=body, timeout=timeout or TIMEOUT_SECONDS)
        except httpx.TimeoutException as exc:
            _failed(f"{name} timed out")
            await asyncio.to_thread(_count_unseen, name, exc, body, since, max_tokens)
            raise ModelError("timeout", name) from exc
        except asyncio.CancelledError as exc:
            # Whoever asked gave up before the timeout here: the setup talk does.
            await asyncio.to_thread(_count_unseen, name, exc, body, since, max_tokens)
            raise
        except httpx.HTTPError as exc:
            await asyncio.to_thread(_count_unseen, name, exc, body, since, max_tokens)
            trouble = ModelError("unavailable", type(exc).__name__)
            continue
        if reply.status_code != 200:
            trouble = _read_error(name, reply.status_code, reply.text)
            continue
        text = await asyncio.to_thread(_finish, purpose, name, reply)
        if text is not None:
            return text
        trouble = ModelError("unavailable", f"{name}: not an answer")
    _failed(str(trouble))
    raise trouble or ModelError("unavailable")


async def stream(purpose: str, system: str, parts: Sequence[Part], *, model: str = "", timeout: float = 0,
                 max_tokens: int = 700, temperature: float = 0.2,
                 talk: Sequence[Tuple[str, str]] = ()) -> AsyncIterator[str]:
    """The words as they are written. Raises [ModelError] only before the first one."""
    await asyncio.to_thread(_within_limit, purpose)
    if _stand_in is not None:
        yield _from_stand_in(purpose, system, parts, None)
        return
    if practice.on():
        for word in re.findall(r"\S+\s*", await asyncio.to_thread(_practised, purpose, parts)):
            yield word
        return
    if not available():
        raise ModelError("unavailable", "resting" if _resting_until else "no model here")
    trouble: Optional[ModelError] = None
    for name in _names(model or QUICK):
        body, since = _body(system, _contents(parts, talk), None, name, max_tokens, temperature), time.monotonic()
        meta: Dict[str, Any] = {}
        started = False
        try:
            url, headers = await asyncio.to_thread(_where, name, True)
            async with _async_client().stream(
                "POST", url, headers=headers, json=body, timeout=timeout or TIMEOUT_SECONDS
            ) as reply:
                if reply.status_code != 200:
                    trouble = _read_error(name, reply.status_code, (await reply.aread()).decode(errors="replace"))
                    continue
                async for line in reply.aiter_lines():
                    if not line.startswith("data:"):
                        continue
                    chunk = json.loads(line[5:])
                    meta = chunk.get("usageMetadata") or meta
                    words = _text_of(chunk)
                    if words:
                        started = True
                        yield words
        except httpx.TimeoutException as exc:
            _failed(f"{name} timed out")
            await asyncio.to_thread(_count_unseen, name, exc, body, since, max_tokens)
            if started:
                return
            raise ModelError("timeout", name) from exc
        except (httpx.HTTPError, ValueError) as exc:
            await asyncio.to_thread(_count_unseen, name, exc, body, since, max_tokens)
            if started:
                return
            trouble = ModelError("unavailable", type(exc).__name__)
            continue
        usage.add(purpose, meta)
        await asyncio.to_thread(spending.count, name, meta)
        _worked()
        return
    _failed(str(trouble))
    raise trouble or ModelError("unavailable")


def _async_client() -> httpx.AsyncClient:
    """One per event loop: tests start a new loop for every question."""
    loop = id(asyncio.get_running_loop())
    client = _async_clients.get(loop)
    if client is None or client.is_closed:
        _async_clients.clear()
        client = _async_clients[loop] = httpx.AsyncClient(timeout=TIMEOUT_SECONDS)
    return client


_NEVER_ASKED = (httpx.ConnectError, httpx.ConnectTimeout, httpx.PoolTimeout, httpx.WriteError, httpx.WriteTimeout)


def _count_unseen(name: str, exc: BaseException, body: Dict[str, Any], since: float, max_tokens: int) -> None:
    """Google writes on when nobody waits any longer, and is paid for it. Not when it was never asked."""
    if not isinstance(exc, _NEVER_ASKED):
        spending.count(name, spending.unseen([body["systemInstruction"], *body["contents"]], time.monotonic() - since, max_tokens))


def _finish(purpose: str, name: str, reply: httpx.Response) -> Optional[str]:
    """What was written, or None when this is no answer of Google's: the wifi of a hotel says 200 too."""
    try:
        found = reply.json()
        text = _text_of(found)
        meta = found.get("usageMetadata") or {}
        usage.add(purpose, meta)
        spending.count(name, meta)
    except (ValueError, AttributeError, TypeError, KeyError, IndexError):
        return None
    _worked()
    return text


def _from_stand_in(purpose: str, system: str, parts: Sequence[Part], schema: Optional[Dict[str, Any]]) -> str:
    try:
        text = _stand_in(purpose, system, list(parts), schema)  # type: ignore[misc]
    except ModelError as exc:
        _failed(str(exc))
        raise
    except Exception as exc:
        _failed(type(exc).__name__)
        raise ModelError("unavailable", type(exc).__name__) from exc
    usage.add(purpose, {})
    _worked()
    return text


def parse(text: str) -> Dict[str, Any]:
    """The JSON object in a reply. Raises [ModelError] when there is none."""
    start, end = text.find("{"), text.rfind("}")
    try:
        found = json.loads(text[start : end + 1]) if 0 <= start < end else None
    except ValueError:
        found = None
    if not isinstance(found, dict):
        raise ModelError("unreadable", text[:80])
    return found


def warm() -> None:
    """Signs in ahead of the first question. Never fails."""
    if _stand_in is None and not practice.on() and available() and not _key():
        try:
            _bearer()
        except Exception as exc:
            print(f"[model] could not sign in early: {type(exc).__name__}")
