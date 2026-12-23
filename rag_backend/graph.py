"""Compiled agent graph.

Nodes are async: the LLM calls stream, and the blocking Firestore reads are
pushed off the event loop with `asyncio.to_thread`. Use `ainvoke`/`astream_events`
(`run_sync` is provided for scripts and tests that are not already async).

Every finished turn is decorated with follow-up chips (and a nudge when
something stands out) so the HTTP layer, the eval harness and the tests all
see the same additive fields. Session memory is loaded before the graph runs
and written back afterwards, keyed by the verified company and the session.
"""

import asyncio
import re
from typing import Any, Dict

from langgraph.graph import END, StateGraph

import hearing
import language
import money
import offers
import persona
import replies
import voice_text
from actions import next_steps
from comprehend import comprehend
from nodes import (
    analytics_agent_node,
    execution_agent_node,
    knowledge_agent_node,
    retrieve_node,
    router_node,
)
from pending import is_cancellation, pending_actions
from state import GraphState
from suggestions import decorate_turn


def route_intent(state: GraphState) -> str:
    intent = state.get("intent", "KNOWLEDGE")
    if intent == "EXECUTION":
        return "execution_agent"
    if intent == "ANALYTICS":
        return "analytics_agent"
    return "knowledge_agent"


workflow = StateGraph(GraphState)

workflow.add_node("router", router_node)
workflow.add_node("retrieve", retrieve_node)
workflow.add_node("execution_agent", execution_agent_node)
workflow.add_node("analytics_agent", analytics_agent_node)
workflow.add_node("knowledge_agent", knowledge_agent_node)

workflow.set_entry_point("router")
workflow.add_edge("router", "retrieve")
workflow.add_conditional_edges(
    "retrieve",
    route_intent,
    {
        "execution_agent": "execution_agent",
        "analytics_agent": "analytics_agent",
        "knowledge_agent": "knowledge_agent",
    },
)
workflow.add_edge("execution_agent", END)
workflow.add_edge("analytics_agent", END)
workflow.add_edge("knowledge_agent", END)

_compiled = workflow.compile()


_REMIND = re.compile(r"\b(?:remind\w*|yaad dila\w*)\b", re.IGNORECASE)


def _prepare(inputs: Dict[str, Any]) -> Dict[str, Any]:
    """Load session memory and hear what was said."""
    from memory import session_memory

    payload = dict(inputs)
    company_id = payload.get("company_id") or "default"
    session_id = payload.get("session_id") or "default"
    memory = session_memory.get(company_id, session_id)
    payload["memory"] = memory
    question = payload.get("question") or ""
    payload["original_question"] = question
    if memory.offer and not pending_actions.get(company_id, session_id):
        # "34 mangwa loon?" "Haan." The yes stands for the whole request.
        if offers.accepted(question, memory.offer):
            payload["accepted"] = question
            question = payload["question"] = memory.offer
        elif is_cancellation(question):
            payload["declined"] = True
    facts = payload.get("facts")
    money.use(getattr(facts, "currency", ""))
    persona.meet(memory.turn, payload.get("user_name") or "")
    if facts is not None:
        heard = hearing.listen(question, facts, payload.get("alternatives") or ())
        payload["heard"] = heard
        # The language someone chats in does not change because one reply was
        # just "20" or a product's name.
        own = language.read(payload.get("accepted") or heard.said)
        brief = (len(heard.tokens) <= 3 or "accepted" in payload) and memory.turn > 0
        language.use("hinglish" if own == "hinglish" or brief and memory.language == "hinglish" else "english")
        if heard.changed:
            question = payload["question"] = heard.text
            payload["original_question"] = heard.said
        if memory.customer and _REMIND.search(question) and not hearing.graph_for(facts).link(
            hearing.words(question), ["customer"]
        ):
            question = payload["question"] = f"{question} {memory.customer}"
    return payload


def _refer(payload: Dict[str, Any]) -> Dict[str, Any]:
    """Settle who or what "it" is, before routing."""
    from memory import resolve_pronoun, rewrite_with_product

    question, facts = payload.get("question") or "", payload.get("facts")
    resolved = resolve_pronoun(question, payload["memory"], facts)
    payload["pronoun_status"] = resolved.get("status") or "none"
    if resolved.get("status") == "resolved" and resolved.get("product") is not None:
        payload["question"] = rewrite_with_product(question, resolved["product"])
        payload["focus_product"] = resolved["product"]
    elif resolved.get("status") in {"ambiguous", "unresolved"}:
        payload["pronoun_options"] = resolved.get("options") or []
    return payload


def _decorate(state: Any, inputs: Any) -> Any:
    if not isinstance(state, dict):
        return state
    payload = inputs if isinstance(inputs, dict) else {}
    facts = state.get("facts") or payload.get("facts")
    question = (
        payload.get("original_question")
        or payload.get("question")
        or state.get("question")
        or ""
    )
    memory = payload.get("memory")
    offered = offers.make(state, facts, memory)
    if offered is not None:
        state["generation"] = offers.add_to(state.get("generation") or "", offered[0])
        state["offer"] = offered[1]
    if facts is not None and state.get("generation"):
        state["generation"] = persona.naturally(state["generation"])
    decorate_turn(state, facts, question, memory=memory)
    hinglish = language.is_hinglish(question)
    aloud = state.get("generation") or ""
    if facts is not None:
        aloud = persona.in_short(aloud, facts)
    asked = [str(s.get("label") or "") for s in state.get("suggestions") or []] if state.get("choosing") else []
    state["speech"] = (
        voice_text.speech(replies.aloud(asked, hinglish), hinglish) if asked
        else voice_text.speech(aloud, hinglish, state.get("sections"))
    )
    # Whether the mic should open by itself once this has been said.
    state["expects_reply"] = bool(
        state.get("offer") or (state.get("response_kind") or "") in {"clarification", "preview", "bulk_preview"}
    )
    if facts is not None and not state.get("pending_action") and state.get("response_kind") != "clarification":
        try:
            state["actions"] = next_steps(state.get("plan"), facts, state.get("permissions")) or None
        except Exception as exc:
            print(f"[actions] no next steps: {exc!r}")
    try:
        from memory import observe_turn, session_memory

        company_id = payload.get("company_id") or state.get("company_id") or "default"
        session_id = payload.get("session_id") or state.get("session_id") or "default"
        if memory is None:
            memory = session_memory.get(company_id, session_id)
        observe_turn(
            memory,
            state,
            payload.get("question") or question,
            facts,
        )
        session_memory.put(memory)
    except Exception as exc:
        print(f"[memory] could not record turn: {exc}")
    return state


async def _ready(inputs: Any) -> Dict[str, Any]:
    """Heard, understood, and with every "it" named."""
    return _refer(await comprehend(_prepare(inputs if isinstance(inputs, dict) else {})))


class _Pipeline:
    """The compiled graph, plus the additive suggestion fields on every turn."""

    def __init__(self, inner: Any):
        self._inner = inner

    def __getattr__(self, name: str) -> Any:
        return getattr(self._inner, name)

    async def ainvoke(self, inputs: Dict[str, Any], *args: Any, **kwargs: Any) -> Dict[str, Any]:
        prepared = await _ready(inputs)
        state = await self._inner.ainvoke(prepared, *args, **kwargs)
        return _decorate(state, prepared)

    async def astream_events(self, inputs: Dict[str, Any], *args: Any, **kwargs: Any):
        prepared = await _ready(inputs)
        async for event in self._inner.astream_events(prepared, *args, **kwargs):
            if (
                isinstance(event, dict)
                and event.get("event") == "on_chain_end"
                and event.get("name") == "LangGraph"
            ):
                data = event.get("data") or {}
                output = data.get("output")
                if isinstance(output, dict):
                    event = {
                        **event,
                        "data": {**data, "output": _decorate(output, prepared)},
                    }
            yield event


rag_pipeline = _Pipeline(_compiled)


def run_sync(inputs: Dict[str, Any]) -> Dict[str, Any]:
    """Blocking entry point for scripts and tests."""
    return asyncio.run(rag_pipeline.ainvoke(inputs))
