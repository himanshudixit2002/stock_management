"""Questions to Nova over the web: ``/api/chat`` and, word by word, ``/api/chat/stream``.

What an app from any release sends and reads back is fixed here. The stream is a line
of JSON for each thing that happens: ``step`` (what is being looked at), ``delta``
(words), ``reset`` (forget the words so far) and ``done``, which holds the whole reply.

A phone that gets no answer sends its question again, by the stream and then without it.
It is worked on once (``_once``): the second gets the reply to the first. Otherwise a
"haan" that had arrived would be a yes to whatever came after it.
"""

from __future__ import annotations

import asyncio
import base64
import hashlib
import json
import time
from collections import OrderedDict
from typing import Any, AsyncIterator, Dict, Iterator, List, Optional, Tuple

from fastapi import APIRouter, Depends
from fastapi.responses import Response, StreamingResponse
from pydantic import BaseModel, Field

import auth
import log
import memory
import model
import nova
import spending
import voice_cloud
from facts import InventoryFacts, fact_store
from names import names_for
from pending import pending_actions

router = APIRouter()
SORRY = "Something went wrong. Please try again."
# Her voice, by the name the app has for it.
_VOICE = "novaVoice"


class ChatMessage(BaseModel):
    role: str
    content: str


class QueryRequest(BaseModel):
    question: str
    # What else the phone thought it might have heard, best first.
    alternatives: Optional[List[str]] = None
    # The first name of whoever asks, so that Nova can use it now and then.
    user_name: Optional[str] = None
    history: Optional[List[ChatMessage]] = None
    session_id: Optional[str] = None
    # The card a yes belongs to. A yes to another one than is waiting does nothing.
    action_id: Optional[str] = None
    # The app can carry out a card that says ``runs: "app"``.
    client_actions: bool = False
    # The answer will be read out, so its recording can be started on.
    spoken: bool = False
    # The same for every try to get this one question answered. Apps before 1.0.42 have none.
    request_id: Optional[str] = None


def session_of(session_id: Optional[str], principal: "auth.Principal") -> str:
    """Whose talk it is. Made from who is signed in, so nobody can name another's."""
    parts = ((principal.uid or "").strip() or "anonymous", (session_id or "").strip() or "default")
    return "u:" + ":".join(hashlib.sha256(p.encode("utf-8")).hexdigest()[:24] for p in parts)


def _line(request: QueryRequest, principal: "auth.Principal") -> nova.Line:
    return nova.Line(
        text=request.question,
        company_id=principal.company_id,
        session_id=session_of(request.session_id, principal),
        permissions=principal.granted(),
        other_ways=[a[:300] for a in (request.alternatives or [])[:4] if a.strip().lower() != request.question.strip().lower()],
        name=(request.user_name or "")[:40],
        app_can=request.client_actions,
        action_id=(request.action_id or "").strip(),
        before=[(m.role == "user", m.content[:600]) for m in (request.history or [])[-4:]],
    )


Work = "asyncio.Task[Tuple[Dict[str, Any], bool]]"
KEPT, KEPT_SECONDS = 500, 600.0
# What was asked lately, by who asked it and its id: (since when, the work on it).
_asked: "OrderedDict[Tuple[str, str, str], Tuple[float, Work]]" = OrderedDict()


async def _answered(request: QueryRequest, line: nova.Line, emit: nova.Emit) -> Tuple[Dict[str, Any], bool]:
    """The whole reply, and whether its words went out on the way."""
    began, before = time.perf_counter(), model.usage.totals()
    facts = await asyncio.to_thread(fact_store.get, line.company_id)
    reply = await nova.turn(line, facts, emit)
    said = bool(reply.pop("streamed", False))
    if request.spoken and not await asyncio.to_thread(spending.is_closed, line.company_id, _VOICE):
        voice_cloud.ahead(reply.get("speech"))
    return _finished(reply, began, line, before, request.spoken), said


def _once(request: QueryRequest, line: nova.Line, emit: nova.Emit) -> Tuple[Work, bool]:
    """The work on [request], and whether it was already under way or done.

    It goes on when the phone hangs up: what it has begun may be a change to the shop."""
    key = (line.company_id, line.session_id, (request.request_id or "").strip()[:80])
    now = time.monotonic()
    since, work = _asked.get(key, (0.0, None))
    failed = work is not None and work.done() and (work.cancelled() or work.exception() is not None)
    if key[2] and work is not None and not failed and now - since < KEPT_SECONDS:
        return work, True
    work = asyncio.create_task(_answered(request, line, emit))
    if key[2]:
        _asked[key] = (now, work)
        _asked.move_to_end(key)
        while len(_asked) > KEPT:
            _asked.popitem(last=False)
    return work, False


def _finished(reply: Dict[str, Any], began: float, line: nova.Line, before: Dict[str, int], spoken: bool) -> Dict[str, Any]:
    """The reply with how long it took, and a line in the log about it."""
    reply["latency_ms"] = max(0, int((time.perf_counter() - began) * 1000))
    after = model.usage.totals()
    log.turn(line.company_id, reply, spoken, {k: max(0, after[k] - before[k]) for k in after})
    reply.pop("model_calls", None)
    reply.pop("did", None)
    return reply


@router.post("/api/chat")
async def chat(request: QueryRequest, principal: auth.Principal = Depends(auth.verified_principal_rate_limited)) -> Dict[str, Any]:
    work, _ = _once(request, _line(request, principal), lambda event: None)
    reply, _ = await asyncio.shield(work)
    return reply


def _event(payload: Dict[str, Any]) -> str:
    return f"data: {json.dumps(payload, ensure_ascii=False)}\n\n"


@router.post("/api/chat/stream")
async def chat_stream(request: QueryRequest, principal: auth.Principal = Depends(auth.verified_principal_rate_limited)) -> StreamingResponse:
    async def events() -> AsyncIterator[str]:
        # Said before the shop is read, because that is the part worth waiting for.
        yield _event({"type": "step", "id": "data", "step": "Looking at your shop", "kind": "data", "status": "active"})
        waiting: "asyncio.Queue[Optional[Dict[str, Any]]]" = asyncio.Queue()
        try:
            work, again = _once(request, _line(request, principal), waiting.put_nowait)
            if not work.done():
                work.add_done_callback(lambda _: waiting.put_nowait(None))
                while (event := await waiting.get()) is not None:
                    yield _event(event)
            reply, said = work.result()
        except Exception as exc:
            log.failed("turn", exc)
            yield _event({"type": "done", "answer": SORRY, "intent": "KNOWLEDGE"})
            return
        if again or not said:
            yield _event({"type": "delta", "content": reply["answer"]})
        yield _event({"type": "done", **reply})

    return StreamingResponse(events(), media_type="text/event-stream", headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"})


class ActionDoneRequest(BaseModel):
    session_id: Optional[str] = None
    # The app can show what comes next. Apps before 1.0.42 only say that they are done.
    shows_next: bool = False
    user_name: Optional[str] = None


@router.post("/api/actions/done")
async def action_done(request: ActionDoneRequest, principal: auth.Principal = Depends(auth.verified_principal)) -> Dict[str, Any]:
    """The app carried out a card, or dropped it. What is known here is old now.

    Without this "how much does Sharma owe", right after noting their payment, would
    get the sum from before. When more was asked for in the same breath ("Sharma paid
    5000 and Gupta 2000"), the card for it comes back as ``next``.
    """
    company_id, session_id = principal.company_id, session_of(request.session_id, principal)
    card = await asyncio.to_thread(pending_actions.get, company_id, session_id)
    if card and card.get("then") and request.shows_next:
        await asyncio.to_thread(pending_actions.clear, company_id, session_id)
        fact_store.bump(company_id)
        facts = await asyncio.to_thread(fact_store.get, company_id)
        line = nova.Line("", company_id, session_id, principal.granted(), name=(request.user_name or "")[:40], app_can=True, after=card["then"])
        began, before = time.perf_counter(), model.usage.totals()
        reply = await nova.turn(line, facts)
        reply.pop("streamed", None)
        return {"status": "success", "next": _finished(reply, began, line, before, False)}
    if card and card.get("then"):
        # The second is what a yes means next.
        session = await asyncio.to_thread(memory.get, company_id, session_id)
        session.offer = nova.changes.ask_from(card["then"][0])
        await asyncio.to_thread(memory.keep, session)
    await asyncio.to_thread(pending_actions.clear, company_id, session_id)
    fact_store.bump(company_id)
    return {"status": "success"}


@router.post("/api/cache/clear")
def clear_cache(company_id: str = Depends(auth.verified_company_id)) -> Dict[str, str]:
    """Look at the shop afresh for the next question."""
    fact_store.bump(company_id)
    return {"status": "success"}


@router.post("/api/warm")
async def warm(principal: auth.Principal = Depends(auth.verified_principal)) -> Dict[str, Any]:
    """Reads the shop before the question arrives.

    The app calls this when somebody presses the mic. It is the slowest part of most
    answers, and it can be done while they are still speaking.
    """
    facts: InventoryFacts = await asyncio.to_thread(fact_store.get, principal.company_id)
    await asyncio.gather(asyncio.to_thread(names_for, facts), asyncio.to_thread(model.warm), asyncio.to_thread(voice_cloud.wake))
    return {"status": "ready", "natural_voice": voice_cloud.enabled()}


class VoiceLine(BaseModel):
    text: str
    lang: str = "en-IN"
    # The same words in every shop, like a question of the setup talk. They are made once for all.
    same: bool = False


class VoiceRequest(BaseModel):
    lines: List[VoiceLine] = Field(max_length=12)


@router.post("/api/voice")
async def voice(request: VoiceRequest, principal: auth.Principal = Depends(auth.verified_principal)) -> StreamingResponse:
    """Lines in Nova's voice, a line of JSON for each piece as soon as it is made.

    First ``voice``, which the app keeps pieces under. Then for each piece ``line``, ``sound``
    (base64), ``ms``, ``ends`` (when each of its words is over) and ``shape`` (how loud), and
    ``end`` after the last piece of a line. ``quiet`` says why there is no more.

    Not counted against the questions a shop may ask: every answer is followed by one of
    these. It has limits of its own (``voice_cloud.py``).
    """
    name = "" if await asyncio.to_thread(spending.is_closed, principal.company_id, _VOICE) else voice_cloud.voice()

    def begin(line: VoiceLine) -> Optional[Iterator[voice_cloud.Piece]]:
        try:
            return voice_cloud.speak(line.text, line.lang, line.same, principal.uid)
        except voice_cloud.Quiet as why:
            if str(why) != "nothing":
                raise
            return None                          # a name in letters she cannot read, say

    def out() -> Iterator[Dict[str, Any]]:
        yield {"voice": voice_cloud.voice_id(name)}
        try:
            if not name:
                raise voice_cloud.Quiet("off")
            # All are begun at once, so that the second is there when the first has been said.
            lines = [begin(line) for line in request.lines]
            if not any(lines):
                raise voice_cloud.Quiet("nothing")
            for at, pieces in enumerate(lines):
                for piece in pieces or ():
                    yield {"line": at, "sound": base64.b64encode(piece.sound).decode(), "ms": piece.ms, "ends": piece.ends, "shape": piece.shape}
                yield {"line": at, "end": True}
            voice_cloud.settle()
        except voice_cloud.Quiet as why:
            yield {"quiet": str(why)}

    return StreamingResponse((json.dumps(row) + "\n" for row in out()), media_type="application/x-ndjson", headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"})


class SpeakRequest(BaseModel):
    text: str
    lang: str = "hi-IN"


@router.post("/api/speak", response_class=Response)
async def speak(request: SpeakRequest, principal: auth.Principal = Depends(auth.verified_principal)) -> Response:
    """The whole line as one clip, for apps before 1.0.46, or 204: they then use the phone's own voice."""
    if await asyncio.to_thread(spending.is_closed, principal.company_id, _VOICE):
        return Response(status_code=204, headers={"x-nova-voice": "off"})
    clip, why = await asyncio.to_thread(voice_cloud.whole, request.text, request.lang, principal.uid)
    if clip is None:
        return Response(status_code=204, headers={"x-nova-voice": why})
    return Response(clip, media_type="audio/mpeg", headers={"Cache-Control": "private, max-age=86400"})
