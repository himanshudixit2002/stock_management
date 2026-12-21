"""Compiled agent graph.

Nodes are async: the LLM calls stream, and the blocking Firestore reads are
pushed off the event loop with `asyncio.to_thread`. Use `ainvoke`/`astream_events`
(`run_sync` is provided for scripts and tests that are not already async).

Every finished turn is decorated with follow-up chips (and a nudge when
something stands out) so the HTTP layer, the eval harness and the tests all
see the same additive fields.
"""

import asyncio
from typing import Any, Dict

from langgraph.graph import END, StateGraph

from nodes import (
    analytics_agent_node,
    execution_agent_node,
    knowledge_agent_node,
    retrieve_node,
    router_node,
)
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


def _decorate(state: Any, inputs: Any) -> Any:
    if not isinstance(state, dict):
        return state
    payload = inputs if isinstance(inputs, dict) else {}
    facts = state.get("facts") or payload.get("facts")
    question = payload.get("question") or state.get("question") or ""
    return decorate_turn(state, facts, question)


class _Pipeline:
    """The compiled graph, plus the additive suggestion fields on every turn."""

    def __init__(self, inner: Any):
        self._inner = inner

    def __getattr__(self, name: str) -> Any:
        return getattr(self._inner, name)

    async def ainvoke(self, inputs: Dict[str, Any], *args: Any, **kwargs: Any) -> Dict[str, Any]:
        state = await self._inner.ainvoke(inputs, *args, **kwargs)
        return _decorate(state, inputs)

    async def astream_events(self, inputs: Dict[str, Any], *args: Any, **kwargs: Any):
        async for event in self._inner.astream_events(inputs, *args, **kwargs):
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
                        "data": {**data, "output": _decorate(output, inputs)},
                    }
            yield event


rag_pipeline = _Pipeline(_compiled)


def run_sync(inputs: Dict[str, Any]) -> Dict[str, Any]:
    """Blocking entry point for scripts and tests."""
    return asyncio.run(rag_pipeline.ainvoke(inputs))
