"""
FastAPI surface for the inventory agent.

Two things changed structurally here:

* `/api/chat/stream` used to run the graph to completion and then re-emit the
  finished string in three-word chunks. It looked like streaming and delivered
  none of the benefit — time-to-first-token was the full generation time. It now
  forwards real model tokens as they arrive.
* Everything used to be pushed onto the default executor with
  `run_in_executor(None, ...)`, which throttles Cloud Run concurrency. The graph
  is async end to end now.

Answers are cached against a fingerprint of the live inventory, so a stock
change anywhere rotates the key and stale answers become unreachable.
"""

import asyncio
import hashlib
import json
import os
import re
import threading
import time
import voice
import voice_cloud
from typing import Any, Dict, List, Optional, Set, Union

import uvicorn
from dotenv import load_dotenv
from fastapi import Depends, FastAPI, HTTPException, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import PlainTextResponse, Response, StreamingResponse
from pydantic import BaseModel, Field

load_dotenv()

import actions
import auth
import bill_ocr
import bills
import comprehend
import embedder
import hearing
import llm as llm_factory
import money
import planner
import reasoner
import shop_scan
import stock_talk
import telemetry
import workspace_setup
import writes
from cache import answer_cache
from facts import fact_store
from graph import rag_pipeline
from inventory_db import db_instance
from knowledge_graph import graph_for
from memory import has_pronoun, observe_turn, session_memory
from nodes import can_view_invoices
from pending import is_cancellation, is_confirmation, is_preview_edit, pending_actions
from resolver import ProductResolver

app = FastAPI(
    title="Inventory Agent API",
    description="Grounded, tool-calling inventory assistant over live Firestore data",
)

# Tracing is configured once, at import, so the first request is instrumented
# like every other one. With no OTLP endpoint set this installs nothing and
# costs nothing.
telemetry.configure()


def _usage_now() -> Dict[str, int]:
    snap = llm_factory.usage.snapshot()
    return {
        "calls": int(snap.get("total_calls", 0)),
        "input_tokens": int(snap.get("total_input_tokens", 0)),
        "output_tokens": int(snap.get("total_output_tokens", 0)),
    }


def _usage_delta(before: Dict[str, int]) -> Dict[str, int]:
    """What this turn cost.

    The usage counter is per-process and cumulative, so a turn's own spend is a
    difference. Under concurrency this attributes some of a neighbour's tokens
    to whichever turn finishes first; the aggregate over an instance stays
    exact, which is the number the cost dashboards are actually built on.
    """
    after = _usage_now()
    return {k: max(0, after[k] - before.get(k, 0)) for k in after}

# The app's own origins only. This was "*", which combined with the missing
# token check meant any page on the internet could read a tenant's inventory.
_ALLOWED_ORIGINS = [
    "https://stockmanagement-27af8.web.app",
    "https://stockmanagement-27af8.firebaseapp.com",
    "https://gpbstockinventory.web.app",
    "https://gpbstockinventory.firebaseapp.com",
    "https://smartshelfkart.com",
    "https://www.smartshelfkart.com",
    "http://localhost:8080",
    "http://127.0.0.1:8080",
]
for _extra in os.environ.get("ALLOWED_ORIGINS", "").split(","):
    _origin = _extra.strip().rstrip("/")
    if _origin and _origin != "*" and _origin not in _ALLOWED_ORIGINS:
        _ALLOWED_ORIGINS.append(_origin)

app.add_middleware(
    CORSMiddleware,
    allow_origins=_ALLOWED_ORIGINS,
    allow_credentials=False,
    allow_methods=["GET", "POST", "OPTIONS"],
    allow_headers=["Content-Type", "Authorization", "x-company-id"],
)


# ---------------------------------------------------------------------------
# Models
# ---------------------------------------------------------------------------

class ChatMessage(BaseModel):
    role: str
    content: str


class QueryRequest(BaseModel):
    question: str
    # What else the speech recogniser thought it might have been, best first.
    alternatives: Optional[List[str]] = None
    # First name of whoever is asking, so Nova can use it now and then.
    user_name: Optional[str] = None
    context: Optional[str] = None
    history: Optional[List[ChatMessage]] = None
    company_id: Optional[str] = "default"
    business_type: Optional[str] = "retail_store"
    session_id: Optional[str] = None
    # Optional confirm token. Older clients omit it; a mismatch is refused
    # without executing, so a stale card cannot apply a newer preview.
    action_id: Optional[str] = None
    # Set by apps that can carry out a card with `runs: "app"` themselves.
    client_actions: bool = False
    # The answer will be read out, so its recording can be started on.
    spoken: bool = False


class QueryResponse(BaseModel):
    answer: str
    retries: int = 0
    intent: Optional[str] = "KNOWLEDGE"
    executed_actions: Optional[List[Dict[str, Any]]] = []
    analytics_data: Optional[Dict[str, Any]] = None
    updated_catalog: Optional[List[Dict[str, Any]]] = None
    answered_by: Optional[str] = None
    clarification_options: Optional[List[Dict[str, Any]]] = None
    pending_action: Optional[Dict[str, Any]] = None
    response_kind: Optional[str] = "prose"
    # Rows behind a list answer, so the client can render cards with actions
    # rather than parsing the markdown table back apart.
    items: Optional[List[Dict[str, Any]]] = None
    # Follow-up chips: [{label, prompt}, ...]. Additive; older clients ignore it.
    suggestions: Optional[List[Dict[str, Any]]] = None
    # One grounded heads-up, also usually present in `answer`.
    nudge: Optional[str] = None
    # Intent-matched visual attachment (bar_chart, metrics, product_card).
    visual: Optional[Dict[str, Any]] = None
    # Real execution steps observed for this turn (never invented reasoning):
    # [{id, step, detail, kind, status, ms}].
    trace: Optional[List[Dict[str, Any]]] = None
    # One entry per question when the message held several:
    # [{title, text, visual, items}]. `answer` carries the same content.
    sections: Optional[List[Dict[str, Any]]] = None
    # What the answer rests on: {as_of, records: [{kind, count}]}.
    evidence: Optional[Dict[str, Any]] = None
    # Next steps offered as buttons: [{label, icon, prompt | open}]. `prompt` is
    # sent as the next message; `open` names a screen.
    actions: Optional[List[Dict[str, Any]]] = None
    latency_ms: Optional[int] = None
    # The answer as it should be spoken: {text, lang}. Hindi is in its own script.
    speech: Optional[Dict[str, Any]] = None
    # Nova asked something, so the app can open the mic for the reply.
    expects_reply: Optional[bool] = None


def _data_step(facts: Any, *, include_invoices: bool = True) -> Dict[str, Any]:
    counted = [f"{len(getattr(facts, 'products', ()) or ()):,} products"]
    batches = len(getattr(facts, "batches", ()) or ())
    invoices = len(getattr(facts, "invoices", ()) or ())
    if batches:
        counted.append(f"{batches:,} batches")
    if invoices and include_invoices:
        counted.append(f"{invoices:,} invoices")
    return {
        "id": "data",
        "step": "Read your live inventory",
        "detail": " · ".join(counted),
        "kind": "data",
        "status": "done",
    }


def _build_trace(
    facts: Any,
    state: Dict[str, Any],
    *,
    cache_hit: bool = False,
    intent: Optional[str] = None,
    visual: Optional[Dict[str, Any]] = None,
    include_invoices: bool = True,
) -> List[Dict[str, Any]]:
    """The finished turn's steps, in the order they happened.

    The same entries were already streamed one by one, so what stays on screen
    is what was shown while it ran.
    """
    steps = [_data_step(facts, include_invoices=include_invoices)]
    if cache_hit:
        steps.append(
            {
                "id": "cache",
                "step": "Reused the answer from a moment ago",
                "detail": "nothing in your stock has changed since",
                "kind": "cache",
                "status": "done",
            }
        )
    steps.extend(
        {**item, "status": "done"}
        for item in state.get("trace_steps") or []
        if isinstance(item, dict) and item.get("step")
    )
    if not cache_hit and not any(s["kind"] == "route" for s in steps):
        resolved = (intent or state.get("intent") or "KNOWLEDGE").title()
        steps.append(
            {"id": "route", "step": "Understood your question", "detail": resolved,
             "kind": "route", "status": "done"}
        )
    if isinstance(visual, dict) and visual.get("type"):
        entry = {
            "id": "visual",
            "step": f"Drew a {str(visual['type']).replace('_', ' ')}",
            "kind": "visual",
            "status": "done",
        }
        detail = visual.get("title") or visual.get("name")
        if detail:
            entry["detail"] = str(detail)
        steps.append(entry)
    return steps


def _evidence(facts: Any, state: Dict[str, Any]) -> Optional[Dict[str, Any]]:
    """What backs the answer; an answer with no records behind it claims none."""
    if state.get("evidence"):
        return state["evidence"]
    items = state.get("items") or []
    if items:
        return reasoner.evidence(facts, {"products": len(items)})
    if state.get("answered_by") == "deterministic" and state.get("visual"):
        single = (state["visual"] or {}).get("type") == "product_card"
        return reasoner.evidence(facts, {"products": 1 if single else len(facts.products)})
    return None


# Everything about an answer that is still true the next time it is asked.
_CACHED_FIELDS = (
    "analytics_data", "clarification_options", "response_kind", "items", "suggestions",
    "visual", "sections", "evidence", "trace_steps", "reasoned", "actions", "offer", "speech", "expects_reply",
)


def _cache_entry(state: Dict[str, Any], answer: str, intent: str) -> Dict[str, Any]:
    entry = {key: state.get(key) for key in _CACHED_FIELDS}
    entry["response_kind"] = entry["response_kind"] or "prose"
    entry.update(answer=_strip_nudge(answer, state.get("nudge")), intent=intent)
    return entry


def _sid(request: QueryRequest, principal: "auth.Principal") -> str:
    """Which conversation a session/pending action belongs to.

    Always scoped to the verified ``principal.uid`` so sending someone else's
    ``session_id`` (including ``uid:<other>``) can never address their slot.
    """
    return _session_key(request.session_id, principal)


def _session_key(session_id: Optional[str], principal: "auth.Principal") -> str:
    uid = (principal.uid or "anonymous").strip() or "anonymous"
    raw = (session_id or "").strip() or "default"
    uid_h = hashlib.sha256(uid.encode("utf-8")).hexdigest()[:24]
    sid_h = hashlib.sha256(raw.encode("utf-8")).hexdigest()[:24]
    return f"u:{uid_h}:{sid_h}"


def _cache_scope(permissions: Optional[Set[str]]) -> str:
    if permissions is None:
        return "none"
    if "*" in permissions:
        return "*"
    return hashlib.sha256(",".join(sorted(permissions)).encode("utf-8")).hexdigest()[:16]


def _strip_nudge(text: str, nudge: Optional[str]) -> str:
    if not nudge or not text:
        return text
    if text.endswith(nudge):
        return text[: -len(nudge)].rstrip()
    return text.replace(f"\n\n{nudge}", "").replace(nudge, "").rstrip()


def _apply_session_nudge(
    cached: Dict[str, Any], facts: Any, question: str, memory: Any
) -> Dict[str, Any]:
    import language
    from suggestions import pick_nudge

    payload = dict(cached)
    answer = payload.get("answer") or payload.get("generation") or ""
    kind = payload.get("response_kind", "prose")
    lang = language.detect(question)
    nudge_kind, note = pick_nudge(
        facts, question, lang=lang, kind=kind, memory=memory, state=payload
    )
    if note and note not in answer:
        already = any(
            marker in answer.lower()
            for marker in (
                "below their threshold", "running low", "out of stock",
                "at zero", "heads-up", "dhyan do", "expire within", "margin i can't",
            )
        )
        if not already:
            answer = answer.rstrip() + "\n\n" + note
            payload["answer"] = answer
            payload["nudge"] = note
            payload["nudge_kind"] = nudge_kind
            return payload
    payload["nudge"] = None
    payload["nudge_kind"] = None
    return payload


def _inputs(
    request: QueryRequest,
    principal: "auth.Principal",
    permissions: Optional[Set[str]] = None,
) -> Dict[str, Any]:
    company_id = principal.company_id
    return {
        "question": request.question,
        "alternatives": [a[:300] for a in (request.alternatives or [])[:5]],
        "user_name": (request.user_name or "")[:40],
        "retries": 0,
        "provided_context": request.context,
        "history": [h.model_dump() for h in request.history] if request.history else [],
        "company_id": company_id,
        "business_type": request.business_type or "retail_store",
        "session_id": _sid(request, principal),
        "confirm_action_id": (request.action_id or "").strip() or None,
        # Carried into the graph so the write choke point can refuse a change
        # the caller is not entitled to make. Reads are unaffected.
        "permissions": permissions,
        "client_actions": bool(request.client_actions),
    }


def _catalog_if_mutated(state: Dict[str, Any], company_id: str) -> Optional[List[Dict[str, Any]]]:
    if not state.get("executed_actions"):
        return None
    facts = fact_store.get(company_id, force=True)
    return [
        {
            "id": p.id,
            "barcode": p.barcode,
            "name": p.name,
            "stock": p.quantity,
            "quantity": p.quantity,
            "min_threshold": p.min_threshold,
            "category": p.category,
            "cost_price": p.cost_price,
            "selling_price": p.selling_price,
        }
        for p in facts.products
    ]


# Answers that carry, or depend on, per-session state are not cacheable.
#
# A preview parks a pending action against the session; serving that preview
# from cache reproduces the card without the action behind it, so confirming
# does nothing. Worse, "cancel" is a perfectly ordinary-looking answer to
# cache — and replaying it would leave the real pending action live, ready for
# a later "confirm" to apply something the user thought they had dropped.
_UNCACHEABLE_KINDS = {"preview", "bulk_preview", "clarification"}


def _cache_may_answer(request: "QueryRequest", principal: "auth.Principal", facts: Any) -> bool:
    """Whether an earlier answer to these words would be an answer to them now."""
    if _bypass_cache(request.question) or request.alternatives:
        return False
    company_id, sid = principal.company_id, _sid(request, principal)
    if pending_actions.get(company_id, sid):
        # Something is waiting for a reply. "Maggi" is now the answer to "which
        # one?", whatever it meant the last time somebody said it.
        return False
    heard = hearing.listen(request.question, facts)
    if _bypass_cache(heard.text) or _is_request(request, facts):
        return False
    return stock_talk.read(heard, facts, session_memory.get(company_id, sid).focus_product(facts)) is None


def _bypass_cache(question: str) -> bool:
    q = (question or "").strip().lower()
    # Pronoun follow-ups and preview edits depend on this session's memory,
    # so a cached answer from another conversation would be the wrong SKU.
    return (
        is_confirmation(q)
        or is_cancellation(q)
        or is_preview_edit(q)
        or has_pronoun(q)
        # "What about Snacks?" means whatever was asked before it.
        or planner.is_follow_up(q)
    )


def _is_request(request: "QueryRequest", facts: Any) -> bool:
    """A thing to do rather than to know. It has to run every time it is said."""
    return bool(request.client_actions) and actions.read(request.question, facts) is not None


def _remember_cached(
    request: QueryRequest,
    principal: "auth.Principal",
    facts: Any,
    cached: Dict[str, Any],
    memory: Any = None,
) -> None:
    """Keep session memory in step even when the answer came from cache."""
    try:
        sid = _sid(request, principal)
        mem = memory if memory is not None else session_memory.get(principal.company_id, sid)
        observe_turn(
            mem,
            {
                "intent": cached.get("intent"),
                "response_kind": cached.get("response_kind"),
                "items": cached.get("items"),
                "generation": cached.get("answer") or cached.get("generation"),
                "pending_action": cached.get("pending_action"),
                "executed_actions": cached.get("executed_actions") or [],
                "nudge_kind": cached.get("nudge_kind"),
                "offer": cached.get("offer"),
            },
            request.question,
            facts,
        )
        session_memory.put(mem)
    except Exception as exc:
        print(f"[memory] could not record cached turn: {exc}")


def _cacheable(state: Dict[str, Any]) -> bool:
    if state.get("pending_action"):
        return False
    if state.get("answered_by") == "fallback":
        # The model did not answer. Keeping that would turn one failed call into
        # fifteen minutes of "I didn't catch that" for everyone who asks.
        return False
    return state.get("response_kind") not in _UNCACHEABLE_KINDS


def _ensure_suggestions(state: Dict[str, Any], facts: Any, question: str) -> Dict[str, Any]:
    """Fill additive suggestion fields, including on cache hits from older entries."""
    if state.get("suggestions") is not None:
        return state
    from suggestions import decorate_turn

    payload = dict(state)
    payload.setdefault("generation", payload.get("answer") or payload.get("generation"))
    decorate_turn(payload, facts, question)
    if payload.get("generation"):
        payload["answer"] = payload["generation"]
    return payload


# ---------------------------------------------------------------------------
# Chat
# ---------------------------------------------------------------------------

@app.post("/api/chat", response_model=QueryResponse)
async def chat_endpoint(
    request: QueryRequest,
    principal: auth.Principal = Depends(auth.verified_principal_rate_limited),
):
    started_at = time.perf_counter()
    company_id = principal.company_id
    business_type = request.business_type or "retail_store"

    with telemetry.turn_span(
        "chat", company_id=company_id, question=request.question
    ) as span:
        perms = principal.granted()
        scope = _cache_scope(perms)
        facts = await asyncio.to_thread(fact_store.get, company_id)
        cached = (
            None
            if not _cache_may_answer(request, principal, facts)
            else answer_cache.get(
                request.question, company_id, facts.fingerprint, business_type, scope=scope
            )
        )
        if cached:
            span.set("agent.cache_hit", True)
            span.set("agent.answered_by", "cache")
            telemetry.metrics.increment("agent.cache_hits")
            mem = session_memory.get(company_id, _sid(request, principal))
            cached = _ensure_suggestions(dict(cached), facts, request.question)
            cached = _apply_session_nudge(cached, facts, request.question, mem)
            _remember_cached(request, principal, facts, cached, memory=mem)
            visual = cached.get("visual")
            latency_ms = max(0, int((time.perf_counter() - started_at) * 1000))
            return QueryResponse(
                answer=cached.get("answer") or cached.get("generation") or "",
                intent=cached.get("intent", "KNOWLEDGE"),
                analytics_data=cached.get("analytics_data"),
                executed_actions=[],
                answered_by="cache",
                clarification_options=cached.get("clarification_options"),
                response_kind=cached.get("response_kind", "prose"),
                items=cached.get("items"),
                suggestions=cached.get("suggestions"),
                nudge=cached.get("nudge"),
                visual=visual,
                trace=_build_trace(
                    facts, cached, cache_hit=True, visual=visual,
                    include_invoices=can_view_invoices(perms),
                ),
                latency_ms=latency_ms,
                sections=cached.get("sections"),
                speech=cached.get("speech"),
                expects_reply=cached.get("expects_reply"),
                actions=cached.get("actions"),
                evidence=_evidence(facts, cached),
            )

        span.set("agent.cache_hit", False)
        telemetry.metrics.increment("agent.cache_misses")

        inputs = _inputs(request, principal, perms)
        inputs["facts"] = facts
        usage_before = _usage_now()
        state = await rag_pipeline.ainvoke(inputs)
        telemetry.record_turn(span, state, _usage_delta(usage_before))

        answer = state.get("generation") or "I couldn't produce an answer for that."
        intent = state.get("intent", "KNOWLEDGE")
        executed = state.get("executed_actions") or []
        visual = state.get("visual")
        latency_ms = max(0, int((time.perf_counter() - started_at) * 1000))

        if executed:
            answer_cache.clear(company_id)
        elif _cacheable(state):
            answer_cache.set(
                request.question,
                company_id,
                facts.fingerprint,
                _cache_entry(state, answer, intent),
                business_type,
                scope=scope,
            )

        return QueryResponse(
            answer=answer,
            retries=state.get("retries", 0),
            intent=intent,
            executed_actions=executed,
            analytics_data=state.get("analytics_data"),
            updated_catalog=await asyncio.to_thread(_catalog_if_mutated, state, company_id),
            answered_by=state.get("answered_by"),
            clarification_options=state.get("clarification_options"),
            pending_action=state.get("pending_action"),
            response_kind=state.get("response_kind", "prose"),
            items=state.get("items"),
            suggestions=state.get("suggestions"),
            nudge=state.get("nudge"),
            visual=visual,
            trace=_build_trace(
                facts, state, intent=intent, visual=visual,
                include_invoices=can_view_invoices(perms),
            ),
            latency_ms=latency_ms,
            sections=state.get("sections"),
            speech=state.get("speech"),
            expects_reply=state.get("expects_reply"),
            actions=state.get("actions"),
            evidence=_evidence(facts, state),
        )


# `[STATS: {...}]` and friends are machine-readable trailers, not prose. They
# belong in the final `answer` (where the client parses them into metric cards),
# never in the visible token stream.
_TAGGED_BLOCK = re.compile(r"\[(?:STATS|ACTION|PENDING):.*?\]", re.DOTALL)


def _display_text(text: str) -> str:
    return _TAGGED_BLOCK.sub("", text or "").strip()


def _sse(payload: Dict[str, Any]) -> str:
    return f"data: {json.dumps(payload)}\n\n"


@app.post("/api/chat/stream")
async def stream_chat_endpoint(
    request: QueryRequest,
    principal: auth.Principal = Depends(auth.verified_principal_rate_limited),
):
    company_id = principal.company_id
    business_type = request.business_type or "retail_store"

    async def events():
        started_at = time.perf_counter()
        perms = principal.granted()
        scope = _cache_scope(perms)
        allow_invoices = can_view_invoices(perms)
        # Said before the load, because the load is the part worth waiting on.
        yield _sse(
            {"type": "step", "id": "data", "step": "Reading your live inventory",
             "kind": "data", "status": "active"}
        )
        facts = await asyncio.to_thread(fact_store.get, company_id)

        cached = (
            None
            if not _cache_may_answer(request, principal, facts)
            else answer_cache.get(
                request.question, company_id, facts.fingerprint, business_type, scope=scope
            )
        )
        if cached:
            mem = session_memory.get(company_id, _sid(request, principal))
            cached = _ensure_suggestions(dict(cached), facts, request.question)
            cached = _apply_session_nudge(cached, facts, request.question, mem)
            _remember_cached(request, principal, facts, cached, memory=mem)
            answer = cached.get("answer") or cached.get("generation") or ""
            visual = cached.get("visual")
            latency_ms = max(0, int((time.perf_counter() - started_at) * 1000))
            steps = _build_trace(
                facts, cached, cache_hit=True, visual=visual, include_invoices=allow_invoices
            )
            yield _sse({"type": "status", "message": "Answering from cache"})
            for step in steps:
                yield _sse({"type": "step", **step})
            if request.spoken:
                voice_cloud.ahead(cached.get("speech"))
            yield _sse({"type": "delta", "content": _display_text(answer)})
            yield _sse(
                {
                    "type": "done",
                    "answer": answer,
                    "intent": cached.get("intent", "KNOWLEDGE"),
                    "analytics_data": cached.get("analytics_data"),
                    "executed_actions": [],
                    "answered_by": "cache",
                    "clarification_options": cached.get("clarification_options"),
                    "response_kind": cached.get("response_kind", "prose"),
                    "items": cached.get("items"),
                    "suggestions": cached.get("suggestions"),
                    "nudge": cached.get("nudge"),
                    "visual": visual,
                    "trace": steps,
                    "latency_ms": latency_ms,
                    "sections": cached.get("sections"),
                    "speech": cached.get("speech"),
                    "expects_reply": cached.get("expects_reply"),
                    "actions": cached.get("actions"),
                    "evidence": _evidence(facts, cached),
                }
            )
            return

        # `status` lines are what clients older than `step` events show.
        yield _sse({"type": "status", "message": f"Reading {len(facts.products)} live SKUs..."})
        yield _sse({"type": "step", **_data_step(facts, include_invoices=allow_invoices)})

        inputs = _inputs(request, principal, perms)
        inputs["facts"] = facts

        state: Dict[str, Any] = {}
        streamed = False
        announced_intent = False
        announced_retrieve = False

        try:
            async for event in rag_pipeline.astream_events(inputs, version="v2"):
                kind = event.get("event")

                if kind == "on_chain_end" and event.get("name") == "router":
                    data = (event.get("data") or {}).get("output") or {}
                    intent = data.get("intent") if isinstance(data, dict) else None
                    if intent and not announced_intent:
                        announced_intent = True
                        yield _sse(
                            {
                                "type": "status",
                                "message": {
                                    "EXECUTION": "Checking the product and stock levels...",
                                    "ANALYTICS": "Crunching your inventory numbers...",
                                }.get(intent, "Checking workspace context..."),
                            }
                        )

                elif kind == "on_chain_end" and event.get("name") == "retrieve":
                    if not announced_retrieve:
                        announced_retrieve = True
                        yield _sse(
                            {
                                "type": "status",
                                "message": "Preparing grounded answer...",
                            }
                        )

                elif kind == "on_custom_event" and event.get("name") == "nova_step":
                    yield _sse({"type": "step", **(event.get("data") or {})})

                elif kind == "on_custom_event" and event.get("name") == "nova_reset":
                    # Text streamed so far was a note before a tool call, or a
                    # draft that failed its check. Neither is the answer.
                    if streamed:
                        streamed = False
                        yield _sse({"type": "reset"})

                elif kind == "on_chat_model_stream":
                    if (event.get("metadata") or {}).get("langgraph_node") == "router":
                        # The router's one-word classification is not prose.
                        continue
                    chunk = (event.get("data") or {}).get("chunk")
                    text = getattr(chunk, "content", "") or ""
                    if isinstance(text, list):
                        text = "".join(
                            p.get("text", "") if isinstance(p, dict) else str(p)
                            for p in text
                        )
                    if text:
                        streamed = True
                        yield _sse({"type": "delta", "content": text})

                elif kind == "on_chain_end" and event.get("name") == "LangGraph":
                    output = (event.get("data") or {}).get("output")
                    if isinstance(output, dict):
                        state = output
        except Exception as exc:
            print(f"[stream] pipeline failed: {exc}")
            yield _sse(
                {
                    "type": "done",
                    "answer": "Something went wrong reaching the assistant. Please try again.",
                    "intent": "KNOWLEDGE",
                }
            )
            return

        if request.spoken:
            voice_cloud.ahead(state.get("speech"))
        if not state.get("suggestions"):
            state = _ensure_suggestions(state, facts, request.question)

        answer = state.get("generation") or "I couldn't produce an answer for that."
        intent = state.get("intent", "KNOWLEDGE")
        executed = state.get("executed_actions") or []
        visual = state.get("visual")
        latency_ms = max(0, int((time.perf_counter() - started_at) * 1000))

        # Deterministic answers and confirmation previews never pass through the
        # model, so nothing streamed — emit them now.
        if not streamed:
            visible = _display_text(answer)
            for i in range(0, len(visible), 120):
                yield _sse({"type": "delta", "content": visible[i : i + 120]})
                await asyncio.sleep(0)

        if executed:
            answer_cache.clear(company_id)
        elif _cacheable(state):
            answer_cache.set(
                request.question,
                company_id,
                facts.fingerprint,
                _cache_entry(state, answer, intent),
                business_type,
                scope=scope,
            )

        yield _sse(
            {
                "type": "done",
                "answer": answer,
                "intent": intent,
                "executed_actions": executed,
                "analytics_data": state.get("analytics_data"),
                "updated_catalog": await asyncio.to_thread(_catalog_if_mutated, state, company_id),
                "answered_by": state.get("answered_by"),
                "clarification_options": state.get("clarification_options"),
                "pending_action": state.get("pending_action"),
                "response_kind": state.get("response_kind", "prose"),
                "items": state.get("items"),
                "suggestions": state.get("suggestions"),
                "nudge": state.get("nudge"),
                "visual": visual,
                "trace": _build_trace(
                    facts, state, intent=intent, visual=visual, include_invoices=allow_invoices
                ),
                "latency_ms": latency_ms,
                "sections": state.get("sections"),
                "speech": state.get("speech"),
                "expects_reply": state.get("expects_reply"),
                "actions": state.get("actions"),
                "evidence": _evidence(facts, state),
            }
        )

    return StreamingResponse(
        events(),
        media_type="text/event-stream",
        headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
    )


# ---------------------------------------------------------------------------
# Inventory sync / ingest
# ---------------------------------------------------------------------------

class ProductIngestItem(BaseModel):
    name: str
    barcode: str
    stock: int
    min_threshold: int = 10
    category: Optional[str] = "General"
    cost_price: Optional[float] = 0.0
    selling_price: Optional[float] = 0.0
    sales_velocity: Optional[float] = 0.0
    lead_time_days: Optional[int] = 3


class ProductIngestRequest(BaseModel):
    products: List[ProductIngestItem]


@app.post("/api/ingest")
async def ingest_endpoint(
    request: ProductIngestRequest,
    # Creates and overwrites product documents, so it needs the same grant the
    # app requires to add a product. Membership alone used to be enough.
    company_id: str = Depends(auth.require_permission("canAddProducts")),
):
    products = [p.model_dump() for p in request.products]
    for product in products:
        await asyncio.to_thread(db_instance.upsert_product, product, company_id)
    fact_store.bump(company_id)
    answer_cache.clear(company_id)
    return {
        "status": "success",
        "message": f"Ingested {len(products)} products.",
    }


class InventorySyncRequest(BaseModel):
    products: List[Dict[str, Any]]


@app.post("/api/inventory/sync")
async def sync_inventory_endpoint(
    request: InventorySyncRequest,
    # Replaces the workspace's whole product set — strictly more destructive
    # than editing one, so it is gated on the edit grant.
    company_id: str = Depends(auth.require_permission("canEditProducts")),
):
    if request.products:
        await asyncio.to_thread(db_instance.replace_user_inventory, request.products, company_id)
    fact_store.bump(company_id)
    answer_cache.clear(company_id)
    facts = await asyncio.to_thread(fact_store.get, company_id, True)
    return {"status": "success", "synced_items_count": len(facts.products)}


@app.get("/api/inventory")
async def get_inventory(company_id: str = Depends(auth.verified_company_id)):
    facts = await asyncio.to_thread(fact_store.get, company_id)
    return {"products": [p.to_dict() for p in facts.products]}


@app.get("/api/inventory/reconcile")
async def reconcile_inventory(
    company_id: str = Depends(auth.verified_company_id)
):
    """Report products whose total and per-location stock disagree.

    Read-only on purpose. Whether the total or the shelf counts are correct is a
    judgement only the owner can make, so this surfaces the drift and leaves the
    repair to them.
    """
    facts = await asyncio.to_thread(fact_store.get, company_id)
    drift = facts.inconsistencies()
    return {
        "status": "success",
        "products_checked": len(facts.products),
        "inconsistent_count": len(drift),
        "inconsistent": drift[:100],
        "note": (
            "quantity and locationQuantities disagree for these products. "
            "The assistant will refuse to change them until the numbers agree, "
            "so a correction is not applied on top of a wrong figure."
        ),
    }


@app.get("/api/inventory/ledger")
def get_inventory_ledger(company_id: str = Depends(auth.verified_company_id)):
    return {"action_ledger": db_instance._get_company(company_id)["action_ledger"]}


# ---------------------------------------------------------------------------
# Agent endpoints — all now computed from real transaction history
# ---------------------------------------------------------------------------

@app.get("/api/agent/autopilot")
async def autopilot_scan(company_id: str = Depends(auth.verified_company_id)):
    facts = await asyncio.to_thread(fact_store.get, company_id)
    recommendations = [
        {
            "barcode": p.barcode,
            "product_name": p.name,
            "current_stock": p.quantity,
            "available_stock": p.available_qty,
            "min_threshold": p.min_threshold,
            "daily_sales_rate": round(p.daily_burn_rate, 3),
            "weekly_sales_velocity": round(p.daily_burn_rate * 7, 2),
            "lead_time_days": p.lead_time_days,
            "reorder_point": p.reorder_point,
            "safety_stock": p.safety_stock,
            "suggested_reorder_qty": p.suggested_reorder_qty,
            "days_of_cover": None if p.days_of_supply >= 999 else round(p.days_of_supply, 1),
            "urgency": (
                "HIGH"
                if p.quantity <= 0 or p.days_of_supply <= p.lead_time_days
                else "MEDIUM"
            ),
        }
        for p in facts.needs_reorder
    ]
    return {
        "status": "success",
        "timestamp": facts.summary(),
        "recommendations_count": len(recommendations),
        "recommendations": recommendations,
    }


@app.get("/api/agent/forecast")
async def predictive_forecast(company_id: str = Depends(auth.verified_company_id)):
    facts = await asyncio.to_thread(fact_store.get, company_id)
    forecasts = [
        {
            "barcode": p.barcode,
            "product_name": p.name,
            "current_stock": p.quantity,
            "available_stock": p.available_qty,
            "daily_sales_rate": round(p.daily_burn_rate, 3),
            "demand_std_dev": round(p.demand_std_dev, 3),
            "statistical_safety_stock": p.safety_stock,
            "projected_30d_demand": round(p.daily_burn_rate * 30, 1),
            "days_until_stockout": round(p.days_of_supply, 1),
            "risk_level": {
                "at_risk": "CRITICAL",
                "dead_stock": "NONE",
                "no_history": "UNKNOWN",
                "overstocked": "LOW",
                "optimal": "MEDIUM",
            }.get(p.health, "UNKNOWN"),
            "revenue_at_risk": round(p.daily_burn_rate * p.lead_time_days * p.selling_price, 2),
            "recommendation": (
                f"Order {p.suggested_reorder_qty} units now"
                if p.needs_reorder
                else "No movement recorded - demand unknown"
                if p.health == "no_history"
                else "No action needed"
            ),
            "units_sold_in_window": p.units_out_window,
            "window_days": facts.window_days,
        }
        for p in sorted(facts.products, key=lambda x: x.days_of_supply)
    ]
    return {
        "status": "success",
        "forecasts_count": len(forecasts),
        "has_sales_history": facts.summary()["has_sales_history"],
        "forecasts": forecasts,
    }


@app.get("/api/agent/anomalies")
async def detect_anomalies(company_id: str = Depends(auth.verified_company_id)):
    facts = await asyncio.to_thread(fact_store.get, company_id)
    money.use(getattr(facts, "currency", ""))
    anomalies: List[Dict[str, Any]] = []

    for p in facts.products:
        if p.quantity <= 0 and p.daily_burn_rate > 0:
            anomalies.append(
                {
                    "type": "STOCKOUT_ON_MOVING_ITEM",
                    "product_name": p.name,
                    "barcode": p.barcode,
                    "severity": "CRITICAL",
                    "description": (
                        f"Out of stock while selling {p.daily_burn_rate:.2f} units/day — "
                        f"roughly {money.money(p.daily_burn_rate * p.selling_price)} of revenue lost per day."
                    ),
                }
            )
        elif p.needs_reorder and p.days_of_supply <= p.lead_time_days:
            anomalies.append(
                {
                    "type": "INSIDE_LEAD_TIME",
                    "product_name": p.name,
                    "barcode": p.barcode,
                    "severity": "HIGH",
                    "description": (
                        f"{p.days_of_supply:.0f} days of cover left but the supplier needs "
                        f"{p.lead_time_days} days — a stockout is already committed unless you order today."
                    ),
                }
            )
        elif p.health == "dead_stock" and p.cost_value > 0 and facts.history_is_reliable:
            anomalies.append(
                {
                    "type": "DEAD_STOCK",
                    "product_name": p.name,
                    "barcode": p.barcode,
                    "severity": "MEDIUM",
                    "description": (
                        f"No movement in {facts.window_days} days with "
                        f"{money.money(p.cost_value)} of capital tied up."
                    ),
                }
            )

    order = {"CRITICAL": 0, "HIGH": 1, "MEDIUM": 2, "LOW": 3}
    anomalies.sort(key=lambda a: order.get(a["severity"], 9))
    return {
        "status": "success",
        "anomalies_count": len(anomalies),
        "anomalies": anomalies,
    }


@app.get("/api/agent/safety_stock")
async def statistical_safety_stock_endpoint(
    company_id: str = Depends(auth.verified_company_id)
):
    facts = await asyncio.to_thread(fact_store.get, company_id)

    # ABC by annualised revenue contribution from real movement.
    ranked = sorted(
        facts.products,
        key=lambda p: -(p.units_out_window * p.selling_price),
    )
    total_value = sum(p.units_out_window * p.selling_price for p in ranked) or 1.0
    abc: Dict[str, List[str]] = {"A": [], "B": [], "C": []}
    cumulative = 0.0
    for p in ranked:
        cumulative += p.units_out_window * p.selling_price
        share = cumulative / total_value
        abc["A" if share <= 0.8 else "B" if share <= 0.95 else "C"].append(p.barcode)

    grade = {bc: g for g, items in abc.items() for bc in items}
    return {
        "status": "success",
        "safety_stock_recommendations_count": len(facts.products),
        "abc_analysis_summary": {k: len(v) for k, v in abc.items()},
        "recommendations": [
            {
                "barcode": p.barcode,
                "name": p.name,
                "current_stock": p.quantity,
                "daily_sales_rate": round(p.daily_burn_rate, 3),
                "demand_std_dev": round(p.demand_std_dev, 3),
                "lead_time_days": p.lead_time_days,
                "statistical_safety_stock": p.safety_stock,
                "reorder_point_rop": p.reorder_point,
                "abc_class": grade.get(p.barcode, "C"),
                "status": "REORDER_NEEDED" if p.needs_reorder else "OPTIMAL",
            }
            for p in facts.products
        ],
    }


@app.get("/api/agent/location_balance")
async def location_balance(company_id: str = Depends(auth.verified_company_id)):
    facts = await asyncio.to_thread(fact_store.get, company_id)
    suggestions = []
    for p in facts.products:
        locations = {k: v for k, v in p.location_quantities.items() if v}
        if len(locations) < 2:
            continue
        richest = max(locations, key=lambda k: locations[k])
        poorest = min(locations, key=lambda k: locations[k])
        surplus = locations[richest]
        deficit = locations[poorest]
        if surplus > max(p.min_threshold, 1) * 2 and deficit <= p.min_threshold:
            suggestions.append(
                {
                    "barcode": p.barcode,
                    "product_name": p.name,
                    "from_location": richest,
                    "to_location": poorest,
                    "suggested_transfer_qty": max(1, (surplus - deficit) // 2),
                    "reason": (
                        f"{richest} holds {surplus} units while {poorest} is down to "
                        f"{deficit}, below its {p.min_threshold} threshold."
                    ),
                }
            )
    return {
        "status": "success",
        "transfer_suggestions_count": len(suggestions),
        "transfer_suggestions": suggestions,
    }


# ---------------------------------------------------------------------------
# Visual audit & voice
# ---------------------------------------------------------------------------

class VisualAuditItem(BaseModel):
    name: str
    count: int


class VisualAuditRequest(BaseModel):
    detected_items: List[VisualAuditItem]


@app.post("/api/agent/visual_audit")
async def process_visual_audit(
    request: VisualAuditRequest,
    # Writes counted quantities straight over system stock — the same thing a
    # stock adjustment does, so it takes the same grant.
    company_id: str = Depends(auth.require_permission("canAdjustStock")),
):
    auth.rate_limit(company_id)
    facts = await asyncio.to_thread(fact_store.get, company_id, True)
    resolver = ProductResolver(facts.products)

    results = []
    for item in request.detected_items:
        resolution = resolver.resolve(item.name)
        if resolution.status == "not_found":
            results.append({"product_name": item.name, "error": "Product not found in catalog"})
            continue
        if resolution.status == "ambiguous":
            results.append(
                {
                    "product_name": item.name,
                    "error": "Ambiguous match — confirm which product",
                    "candidates": resolution.options(),
                }
            )
            continue

        product = resolution.product
        outcome = await asyncio.to_thread(
            writes.audit_inventory,
            product,
            item.count,
            f"Visual audit: counted {item.count}",
            company_id,
        )
        results.append(
            {
                "product_name": product.name,
                "barcode": product.barcode,
                "expected_stock": product.quantity,
                "visual_counted_stock": item.count,
                "discrepancy": item.count - product.quantity,
                "success": outcome.get("success", False),
            }
        )

    fact_store.bump(company_id)
    answer_cache.clear(company_id)
    return {
        "status": "success",
        "audit_summary": {
            "timestamp": facts.generated_at,
            "audited_items_count": len(results),
            "results": results,
        },
    }


class VoiceCommandRequest(BaseModel):
    speech_text: str


@app.post("/api/agent/voice_command")
async def process_voice_command_endpoint(
    request: VoiceCommandRequest,
    # Spoken commands move stock, so this is a write route despite reading like
    # a query one.
    company_id: str = Depends(auth.require_permission("canAdjustStock")),
):
    auth.rate_limit(company_id)
    result = await asyncio.to_thread(
        voice.process_voice_command, request.speech_text, company_id
    )
    fact_store.bump(company_id)
    answer_cache.clear(company_id)
    return result


# ---------------------------------------------------------------------------
# Supplier bill OCR — scan is read-only; commit writes only after confirm
# ---------------------------------------------------------------------------

class BillScanRequest(BaseModel):
    file_base64: str
    mime_type: Optional[str] = "image/jpeg"
    filename: Optional[str] = None


class BillCandidateModel(BaseModel):
    product_id: str
    barcode: str = ""
    name: str
    current_stock: int = 0
    unit: str = "pcs"
    cost_price: float = 0.0
    score: float = 0.0
    location: str = ""


class BillNewItemModel(BaseModel):
    name: str
    qty: float = 0
    unit: str = "pcs"
    buy_rate: float = 0.0


class BillScanLineModel(BaseModel):
    line_id: str
    raw_name: str
    qty: float = 0
    unit: str = "pcs"
    buy_rate: float = 0.0
    confidence: float = 0.0
    qty_confidence: float = 0.0
    rate_confidence: float = 0.0
    low_confidence_qty: bool = False
    low_confidence_rate: bool = False
    status: str
    matched_product: Optional[BillCandidateModel] = None
    candidates: List[BillCandidateModel] = []
    new_item: Optional[BillNewItemModel] = None
    before_stock: Optional[int] = None
    after_stock: Optional[int] = None
    checked: bool = True


class BillScanResponse(BaseModel):
    supplier_name: str = ""
    bill_number: str = ""
    bill_date: str = ""
    total_amount: float = 0.0
    line_count: int = 0
    lines: List[BillScanLineModel] = []
    mime_type: str = ""
    wrote: bool = False


class BillCommitLine(BaseModel):
    line_id: Optional[str] = None
    checked: bool = True
    status: str = "matched"
    product_id: Optional[str] = None
    barcode: Optional[str] = None
    create_new: bool = False
    name: Optional[str] = None
    raw_name: Optional[str] = None
    qty: float = 0
    unit: str = "pcs"
    buy_rate: float = 0.0
    location: Optional[str] = None


class BillCommitRequest(BaseModel):
    supplier_name: Optional[str] = ""
    bill_number: Optional[str] = ""
    bill_date: Optional[str] = ""
    lines: List[BillCommitLine]
    idempotency_key: Optional[str] = None


class BillCommitResultLine(BaseModel):
    kind: str
    product_id: Optional[str] = None
    product_name: Optional[str] = None
    barcode: Optional[str] = None
    old_stock: Optional[int] = None
    new_stock: Optional[int] = None
    quantity: Optional[int] = None
    buy_rate: Optional[float] = None
    cost_price: Optional[float] = None


class BillCommitResponse(BaseModel):
    success: bool
    added: int = 0
    supplier_name: str = ""
    bill_number: str = ""
    results: List[BillCommitResultLine] = []
    message: str = ""
    error: Optional[str] = None


def _ocr_http(exc: bill_ocr.BillOcrError) -> HTTPException:
    return HTTPException(
        status_code=exc.status_code,
        detail={"error": exc.code, "message": exc.message},
    )


_MAX_BILL_JSON_BYTES = bill_ocr.MAX_BASE64_CHARS + 65536
_MAX_BILL_MULTIPART_BYTES = bill_ocr.MAX_UPLOAD_BYTES + 256 * 1024
_UPLOAD_CHUNK_BYTES = 64 * 1024


def _check_content_length(request: Request, max_bytes: int) -> None:
    raw = request.headers.get("content-length")
    if not raw:
        return
    try:
        length = int(raw)
    except ValueError:
        return
    if length > max_bytes:
        raise HTTPException(
            status_code=413,
            detail={
                "error": "file_too_large",
                "message": f"Bill files must be under {bill_ocr.MAX_UPLOAD_BYTES // (1024 * 1024)} MB.",
            },
        )


async def _read_body_bounded(request: Request, max_bytes: int) -> bytes:
    _check_content_length(request, max_bytes)
    buf = bytearray()
    async for chunk in request.stream():
        if len(buf) + len(chunk) > max_bytes:
            raise HTTPException(
                status_code=413,
                detail={
                    "error": "file_too_large",
                    "message": f"Bill files must be under {bill_ocr.MAX_UPLOAD_BYTES // (1024 * 1024)} MB.",
                },
            )
        buf.extend(chunk)
    return bytes(buf)


async def _read_bill_upload(request: Request) -> tuple:
    content_type = (request.headers.get("content-type") or "").lower()
    if "multipart/form-data" in content_type:
        _check_content_length(request, _MAX_BILL_MULTIPART_BYTES)
        form = await request.form()
        try:
            upload = form.get("file") or form.get("bill")
            if upload is None or isinstance(upload, str) or not hasattr(upload, "read"):
                raise HTTPException(
                    status_code=400,
                    detail={"error": "empty_file", "message": "Attach a photo or PDF of the bill."},
                )
            buf = bytearray()
            while True:
                chunk = await upload.read(_UPLOAD_CHUNK_BYTES)
                if not chunk:
                    break
                if len(buf) + len(chunk) > bill_ocr.MAX_UPLOAD_BYTES:
                    raise HTTPException(
                        status_code=413,
                        detail={
                            "error": "file_too_large",
                            "message": f"Bill files must be under {bill_ocr.MAX_UPLOAD_BYTES // (1024 * 1024)} MB.",
                        },
                    )
                buf.extend(chunk)
            mime = getattr(upload, "content_type", None) or str(form.get("mime_type") or "")
            filename = getattr(upload, "filename", None) or str(form.get("filename") or "")
            return bytes(buf), mime, filename
        finally:
            await form.close()

    try:
        raw_body = await _read_body_bounded(request, _MAX_BILL_JSON_BYTES)
        body = json.loads(raw_body)
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(
            status_code=400,
            detail={"error": "invalid_body", "message": "Send a photo or PDF as base64 or multipart."},
        )
    if not isinstance(body, dict):
        raise HTTPException(
            status_code=400,
            detail={"error": "invalid_body", "message": "Send a photo or PDF as base64 or multipart."},
        )
    raw = body.get("file_base64") or body.get("image_base64") or body.get("data")
    if not isinstance(raw, str):
        raise HTTPException(
            status_code=400,
            detail={"error": "empty_file", "message": "The uploaded bill file is empty."},
        )
    data = bill_ocr.decode_base64_payload(raw)
    return data, str(body.get("mime_type") or ""), str(body.get("filename") or "")


@app.post("/api/bills/scan", response_model=BillScanResponse)
async def scan_supplier_bill(
    request: Request,
    company_id: str = Depends(auth.require_permission("canStockIn")),
):
    """Read a supplier bill and match lines. Never writes stock."""
    auth.rate_limit(company_id)
    try:
        data, mime, filename = await _read_bill_upload(request)
        result = await asyncio.to_thread(
            bills.scan_bill, company_id, data, mime, filename
        )
    except bill_ocr.BillOcrError as exc:
        raise _ocr_http(exc)
    return BillScanResponse(**result)


@app.post("/api/bills/commit", response_model=BillCommitResponse)
async def commit_supplier_bill(
    request: BillCommitRequest,
    http_request: Request,
    company_id: str = Depends(auth.require_permission("canStockIn")),
):
    """Write confirmed bill lines to the ledger. Scan never calls this."""
    auth.rate_limit(company_id)
    principal = getattr(http_request.state, "principal", None)
    can_add_products = bool(principal.has("canAddProducts")) if principal is not None else False
    can_edit_products = bool(principal.has("canEditProducts")) if principal is not None else False
    payload = request.model_dump()
    outcome = await asyncio.to_thread(
        bills.commit_bill,
        company_id,
        payload,
        can_add_products=can_add_products,
        can_edit_products=can_edit_products,
    )
    if not outcome.get("success"):
        status = int(
            outcome.get("status_code")
            or (403 if outcome.get("error") == "permission_denied" else 400)
        )
        detail: Dict[str, Any] = {
            "error": outcome.get("error") or "commit_failed",
            "message": outcome.get("message") or "Could not add this bill to stock.",
        }
        if "results" in outcome:
            detail["results"] = outcome.get("results") or []
        if "added" in outcome:
            detail["added"] = outcome.get("added") or 0
        raise HTTPException(status_code=status, detail=detail)
    answer_cache.clear(company_id)
    return BillCommitResponse(**outcome)


# ---------------------------------------------------------------------------
# Shop scan: products from photos of the shelves. Proposes only, never writes
# ---------------------------------------------------------------------------

class ScannedGstModel(BaseModel):
    hsn: str
    rate: Optional[float] = None
    label: str = ""


class ScannedProductModel(BaseModel):
    photo: int = -1
    box: Optional[List[float]] = None
    name: str
    name_clear: bool = False
    brand: str = ""
    size: str = ""
    category: str = ""
    unit: str = ""
    visible: int = 0
    mrp: Optional[float] = None
    mrp_text: str = ""
    barcode: str = ""
    price: Optional[float] = None
    price_sure: bool = False
    cost: Optional[float] = None
    cost_sure: bool = False
    quantity: Optional[int] = None
    quantity_sure: bool = False
    said: str = ""
    gst: Optional[ScannedGstModel] = None


class ShopScanResponse(BaseModel):
    items: List[ScannedProductModel] = []
    heard: str = ""
    problem: str = ""
    photos_left: int = 0
    monthly_photos: int = 0


class ShopScanAllowanceResponse(BaseModel):
    photos_left: int = 0
    monthly_photos: int = 0


def _shop_scan_http(exc: shop_scan.ShopScanError) -> HTTPException:
    return HTTPException(
        status_code=exc.status_code, detail={"error": exc.code, "message": exc.message}
    )


async def _read_shop_scan(request: Request) -> Dict[str, Any]:
    too_large = shop_scan.ShopScanError(
        "file_too_large", "Those photos are too large. Send fewer at a time.", 413
    )
    declared = request.headers.get("content-length") or ""
    if declared.isdigit() and int(declared) > shop_scan.MAX_BODY_BYTES:
        raise too_large
    raw = bytearray()
    async for chunk in request.stream():
        if len(raw) + len(chunk) > shop_scan.MAX_BODY_BYTES:
            raise too_large
        raw.extend(chunk)
    try:
        body = json.loads(bytes(raw))
    except ValueError:
        body = None
    if not isinstance(body, dict):
        raise shop_scan.ShopScanError("invalid_body", "Those photos did not arrive. Please try again.", 400)
    return body


@app.post("/api/products/scan", response_model=ShopScanResponse)
async def scan_shop(
    request: Request,
    company_id: str = Depends(auth.require_permission("canAddProducts")),
):
    """Propose products from shelf photos and a recording. Writes no products."""
    auth.rate_limit(company_id)
    try:
        body = await _read_shop_scan(request)
        return await asyncio.to_thread(shop_scan.scan, company_id, body)
    except shop_scan.ShopScanError as exc:
        raise _shop_scan_http(exc) from exc


@app.get("/api/products/scan/allowance", response_model=ShopScanAllowanceResponse)
async def shop_scan_allowance(
    company_id: str = Depends(auth.require_permission("canAddProducts")),
):
    """How many photos this shop can still have read this month."""
    try:
        left = await asyncio.to_thread(shop_scan.photos_left, company_id)
    except Exception as exc:
        raise _shop_scan_http(
            shop_scan.ShopScanError("unavailable", "Reading photos is not available right now.", 503)
        ) from exc
    return {"photos_left": left, "monthly_photos": shop_scan.MONTHLY_PHOTOS}


# ---------------------------------------------------------------------------
# Swarm (background autopilot)
# ---------------------------------------------------------------------------

from agent_swarm import AutonomousSwarm

swarm_instance = AutonomousSwarm(db=db_instance)


class SwarmEventRequest(BaseModel):
    event_name: str
    payload: Dict[str, Any] = {}


class SwarmQueryRequest(BaseModel):
    query: str


class POApprovalRequest(BaseModel):
    po_id: str


class GuardrailValidationRequest(BaseModel):
    action_type: str
    payload: Dict[str, Any]
    barcode: Optional[str] = None


@app.post("/api/swarm/trigger")
def trigger_swarm_event(
    request: SwarmEventRequest,
    # A LOW_STOCK trigger runs the same sweep as autopilot and can create or
    # queue purchase orders, so membership alone is not enough.
    company_id: str = Depends(auth.require_permission("canCreatePurchaseOrders")),
):
    auth.rate_limit(company_id)
    return {
        "status": "success",
        "result": swarm_instance.process_event_trigger(
            request.event_name, request.payload, company_id=company_id
        ),
    }


@app.post("/api/swarm/autopilot")
def run_swarm_autopilot(
    # The sweep drafts and auto-creates purchase orders. A viewer who can read
    # the workspace must not be able to start that.
    company_id: str = Depends(auth.require_permission("canCreatePurchaseOrders")),
):
    auth.rate_limit(company_id)
    return {
        "status": "success",
        "sweep_results": swarm_instance.run_full_autopilot_sweep(company_id=company_id),
        "pending_pos": swarm_instance.get_pending_pos(company_id),
    }


@app.get("/api/swarm/logs")
def get_swarm_logs(company_id: str = Depends(auth.verified_company_id)):
    return {
        "status": "success",
        "episodic_memory": swarm_instance.get_logs(company_id),
        "pending_pos": swarm_instance.get_pending_pos(company_id),
    }


@app.post("/api/swarm/approve_po")
def approve_pending_po_endpoint(
    request: POApprovalRequest,
    # Approving commits a purchase order, so it needs the grant the app requires
    # to sign one off. Lookup is scoped to the caller's company_id, so a PO
    # queued in another workspace is indistinguishable from a missing id.
    company_id: str = Depends(auth.require_permission("canApprovePurchaseOrders")),
):
    auth.rate_limit(company_id)
    result = swarm_instance.approve_pending_po(request.po_id, company_id=company_id)
    # A PO owned by another tenant is reported as missing. Returning 404 (and
    # the same body as a genuinely unknown id) keeps the other workspace's
    # queue invisible and unmodified.
    if result.get("code") == "not_found":
        raise HTTPException(status_code=404, detail=result)
    return result


@app.post("/api/swarm/query")
def query_swarm(
    request: SwarmQueryRequest, company_id: str = Depends(auth.verified_company_id_rate_limited)
):
    return {"status": "success", "result": swarm_instance.process_query(request.query, company_id=company_id)}


@app.post("/api/guardrails/validate")
async def validate_guardrails(
    request: GuardrailValidationRequest,
    company_id: str = Depends(auth.verified_company_id),
):
    facts = await asyncio.to_thread(fact_store.get, company_id)
    product = facts.lookup(request.barcode) if request.barcode else None
    item = (
        {"stock": product.quantity, "cost_price": product.cost_price} if product else None
    )
    result = swarm_instance.guardrails.validate_action(
        request.action_type, request.payload, item
    )
    return {
        "status": "success",
        "passed": result.passed,
        "requires_human_approval": result.requires_human_approval,
        "risk_level": result.risk_level,
        "reasons": result.reasons,
        "sanitized_payload": result.sanitized_payload,
    }


# ---------------------------------------------------------------------------
# Ops
# ---------------------------------------------------------------------------

@app.post("/api/warm")
async def warm(principal: auth.Principal = Depends(auth.verified_principal)):
    """Load the shop before the question arrives.

    The app calls this when someone presses the mic. Reading a whole shop is the
    slowest part of most answers, and it can happen while they are still
    speaking. A snapshot that is already fresh costs nothing to ask for again.
    """
    facts = await asyncio.to_thread(fact_store.get, principal.company_id)
    await asyncio.to_thread(graph_for, facts)
    return {"status": "ready", "natural_voice": voice_cloud.enabled()}


class SpeakRequest(BaseModel):
    text: str
    lang: str = "hi-IN"


@app.post("/api/speak", response_class=Response, responses={200: {"content": {"audio/mpeg": {}}}, 204: {}})
async def speak(
    request: SpeakRequest,
    # Not counted against the questions a shop may ask: every answer is followed
    # by one of these. It has a monthly limit of its own.
    _: auth.Principal = Depends(auth.verified_principal),
):
    """One line in the natural voice, or 204 to say it with the phone's own."""
    clip, why = await asyncio.to_thread(voice_cloud.say, request.text, request.lang)
    if clip is None:
        return Response(status_code=204, headers={"x-nova-voice": why})
    return Response(clip, media_type="audio/mpeg", headers={"Cache-Control": "private, max-age=86400"})


class SetupPlanRequest(BaseModel):
    description: str = Field(max_length=workspace_setup.MAX_DESCRIPTION_CHARS)
    business_name: str = Field(default="", max_length=120)


class SetupDetailsModel(BaseModel):
    business_name: str = ""
    owner_name: str = ""
    phone: str = ""
    email: str = ""
    address: str = ""
    state: str = ""
    gstin: str = ""
    upi_id: str = ""


class SetupItemModel(BaseModel):
    name: str
    category: str = ""
    unit: str = ""
    price: Optional[float] = None
    cost: Optional[float] = None
    quantity: Optional[int] = None


class SetupChangeModel(BaseModel):
    """One setting and what it should be: a switch, a number, words or names."""

    id: str
    value: Union[bool, int, float, str, List[str]]


class SetupPlanResponse(BaseModel):
    business_type: str
    business_label: str = ""
    summary: str = ""
    details: SetupDetailsModel
    tax_rate: Optional[float] = None
    needs: List[str]
    unsure: List[str]
    categories: List[str]
    units: List[str]
    sizes: List[str]
    locations: List[str]
    brands: List[str]
    items: List[SetupItemModel]
    settings: List[SetupChangeModel] = Field(default_factory=list)


@app.post("/api/setup/plan", response_model=SetupPlanResponse)
async def plan_workspace_setup(
    request: SetupPlanRequest,
    # Only the people who may save workspace settings can act on a proposal, so
    # nobody else spends a model call asking for one.
    company_id: str = Depends(auth.require_permission("canManageCompanySettings")),
):
    """Propose how the app should be set up for this business. Writes nothing."""
    auth.rate_limit(company_id)
    try:
        return await workspace_setup.plan(request.description, request.business_name)
    except workspace_setup.SetupError as exc:
        raise HTTPException(
            status_code=exc.status_code,
            detail={"error": exc.code, "message": exc.message},
        ) from exc


class SetupChatTurn(BaseModel):
    mine: bool = False
    text: str = Field(default="", max_length=1000)


class SetupChatRequest(BaseModel):
    message: str = Field(max_length=workspace_setup.MAX_MESSAGE_CHARS)
    asking: Optional[str] = Field(default=None, max_length=60)
    on: List[str] = Field(default_factory=list, max_length=60)
    settings: Dict[str, str] = Field(default_factory=dict)
    history: List[SetupChatTurn] = Field(default_factory=list, max_length=12)


class SetupChatResponse(BaseModel):
    reply: str = ""
    answer: Optional[Union[bool, int, float, str, List[str]]] = None
    changes: List[SetupChangeModel]
    # With a number that was not found in their words. The app asks before it saves.
    maybe: List[SetupChangeModel] = Field(default_factory=list)
    # They have none of what was asked for: no brands, no GST number.
    none: bool = False
    show: List[str]


@app.post("/api/setup/chat", response_model=SetupChatResponse)
async def setup_chat(
    request: SetupChatRequest,
    company_id: str = Depends(auth.require_permission("canManageCompanySettings")),
):
    """What an owner meant by a line in the setup talk. Writes nothing."""
    auth.rate_limit(company_id)
    try:
        return await workspace_setup.chat(
            request.message,
            asking=request.asking or "",
            on=request.on,
            settings=request.settings,
            history=[turn.model_dump() for turn in request.history],
        )
    except workspace_setup.SetupError as exc:
        raise HTTPException(
            status_code=exc.status_code,
            detail={"error": exc.code, "message": exc.message},
        ) from exc


class ActionDoneRequest(BaseModel):
    session_id: Optional[str] = None


@app.post("/api/actions/done")
async def action_done(
    request: ActionDoneRequest,
    principal: auth.Principal = Depends(auth.verified_principal),
):
    """The app carried out (or dropped) a card, so what is known here is stale.

    Without this the next answer could be up to a snapshot old: "how much does
    Sharma owe" straight after recording their payment.
    """
    company_id = principal.company_id
    pending_actions.clear(company_id, _session_key(request.session_id, principal))
    fact_store.bump(company_id)
    answer_cache.clear(company_id)
    return {"status": "success"}


@app.post("/api/cache/clear")
def clear_cache(company_id: str = Depends(auth.verified_company_id)):
    # Scoped to the verified company. Previously a request with no header
    # cleared *every* company's cached answers. Membership is enough: the chat
    # UI calls this for any signed-in member, and the mutation cannot reach
    # another tenant's answers.
    answer_cache.clear(company_id)
    fact_store.bump(company_id)
    return {"status": "success", "scope": company_id}


@app.get("/api/cache/stats")
def get_cache_stats(_: auth.Principal = Depends(auth.require_super_admin)):
    # Process-wide counters across every tenant: platform super-admins or METRICS_TOKEN only.
    return {
        "status": "success",
        "answer_cache": answer_cache.stats(),
        "fact_store": fact_store.stats(),
        "llm": llm_factory.health(),
    }


if os.environ.get("K_SERVICE") or os.environ.get("FLY_APP_NAME"):
    # On a real server, signing in to Google and reading the meanings is done
    # before the first question, not during it.
    threading.Thread(target=comprehend.warm, daemon=True).start()


@app.get("/health")
async def health_check():
    # Deliberately unauthenticated so Cloud Run can probe it, and deliberately
    # tenant-free: it used to accept an x-company-id and report that workspace's
    # inventory fingerprint and source, which leaked whether a company id was
    # real to anyone who asked.
    payload: Dict[str, Any] = {
        "status": "ok",
        "llm": llm_factory.health()["models"],
        "provider": llm_factory.active_provider() or "lazy",
        # False while Google is refusing the model: answers then come from the
        # records alone. Only yes or no, as anyone may ask.
        "model_answering": llm_factory.health()["answering"],
        "understands_by_meaning": embedder.available(),
    }
    return payload


@app.get("/metrics")
async def metrics_endpoint(_: None = Depends(auth.verified_metrics_scrape)):
    """Prometheus scrape target, behind ``METRICS_TOKEN``.

    Workspace identity never appears in the output regardless — tenants are
    hashed where the span is created, not on the way out — but the counters
    still describe a customer's traffic, so this is not open the way /health is.
    """
    return PlainTextResponse(
        telemetry.metrics.render_prometheus(),
        media_type="text/plain; version=0.0.4; charset=utf-8",
    )


@app.get("/api/observability/summary")
async def observability_summary(
    _: auth.Principal = Depends(auth.require_super_admin),
):
    """The same process-wide counters as JSON, for platform super-admins only."""
    snapshot = telemetry.metrics.snapshot()
    counters = snapshot["counters"]
    turns = counters.get("agent.turns", 0)
    free = counters.get("agent.zero_token_turns", 0)
    return {
        "turns": turns,
        # The headline the eval harness also reports, measured live: what share
        # of real traffic never reached a model.
        "zero_token_turn_pct": round(100 * free / turns, 1) if turns else 0.0,
        "cache_hit_pct": _hit_rate(
            counters.get("agent.cache_hits", 0), counters.get("agent.cache_misses", 0)
        ),
        "tokens": {
            "input": counters.get("agent.tokens.input", 0),
            "output": counters.get("agent.tokens.output", 0),
        },
        "estimated_cost_usd": snapshot["totals"].get("agent.cost_usd", 0.0),
        "latency_ms": snapshot["latency_ms"],
        "by_intent": {
            k.rsplit(".", 1)[-1]: v
            for k, v in counters.items()
            if k.startswith("agent.intent.")
        },
        "by_answered_by": {
            k.rsplit(".", 1)[-1]: v
            for k, v in counters.items()
            if k.startswith("agent.answered_by.")
        },
    }


def _hit_rate(hits: int, misses: int) -> float:
    total = hits + misses
    return round(100 * hits / total, 1) if total else 0.0


if __name__ == "__main__":
    uvicorn.run(app, host="0.0.0.0", port=8000)
