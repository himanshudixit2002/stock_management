"""What a streaming client sees: live steps, then the answer, and nothing else."""

import testkit  # sets OFFLINE_MODE

import json
import re

import llm as llm_factory
import pytest
from cache import answer_cache
from fastapi.testclient import TestClient
from langchain_core.language_models.fake_chat_models import GenericFakeChatModel
from langchain_core.messages import AIMessage, AIMessageChunk
from langchain_core.outputs import ChatGenerationChunk

import main

CID = "stream_steps_test"


class StreamingFake(GenericFakeChatModel):
    """Streams word by word like a real provider, tool calls included."""

    def bind_tools(self, tools, **kwargs):
        return self

    def _stream(self, messages, stop=None, run_manager=None, **kwargs):
        reply = next(self.messages)
        for piece in re.findall(r"\S+\s*", reply.content):
            chunk = ChatGenerationChunk(message=AIMessageChunk(content=piece))
            if run_manager:
                run_manager.on_llm_new_token(piece, chunk=chunk)
            yield chunk
        if reply.tool_calls:
            yield ChatGenerationChunk(
                message=AIMessageChunk(
                    content="",
                    tool_call_chunks=[
                        {"name": c["name"], "args": json.dumps(c["args"]), "id": c["id"], "index": i}
                        for i, c in enumerate(reply.tool_calls)
                    ],
                )
            )


@pytest.fixture()
def client(monkeypatch):
    testkit.seed(company_id=CID)
    answer_cache.clear(CID)
    return TestClient(main.app)


def script(monkeypatch, *replies, router="KNOWLEDGE"):
    """Serve the agent [replies] in order, and the router one word."""
    agent = StreamingFake(messages=iter(replies))

    def get_llm(tier=llm_factory.AGENT, temperature=0.0, tools=None):
        if tier == llm_factory.ROUTER:
            return StreamingFake(messages=iter([AIMessage(content=router)] * 4))
        return agent

    monkeypatch.setattr(llm_factory, "get_llm", get_llm)


def stream(client, question, history=None):
    response = client.post(
        "/api/chat/stream",
        json={"question": question, "session_id": "s1", "history": history},
        headers=testkit.headers(CID),
    )
    assert response.status_code == 200, response.text
    return [json.loads(line[6:]) for line in response.text.splitlines() if line.startswith("data: ")]


def shown_text(events):
    """What is on screen once every delta and reset has been applied."""
    text = ""
    for event in events:
        if event["type"] == "delta":
            text += event["content"]
        elif event["type"] == "reset":
            text = ""
    return text


def test_steps_arrive_before_the_answer_and_match_the_trace(client):
    events = stream(client, "low stock in Dairy")
    kinds = [e["type"] for e in events]
    assert kinds.index("step") < kinds.index("delta") < kinds.index("done")
    assert events[0] == {"type": "step", "id": "data", "step": "Reading your live inventory",
                         "kind": "data", "status": "active"}
    done = events[-1]
    live = {e["id"]: e["step"] for e in events if e["type"] == "step"}
    finished = {s["id"]: s["step"] for s in done["trace"] if s["id"] != "visual"}
    assert live == finished
    assert any("Dairy" in s["step"] for s in done["trace"])
    assert done["evidence"]["records"] == [{"kind": "products", "count": 1}]
    assert done["answered_by"] == "deterministic"


def test_cached_answer_keeps_its_working(client):
    first = stream(client, "low stock in Dairy")[-1]
    second = stream(client, "low stock in Dairy")[-1]
    assert second["answered_by"] == "cache"
    assert second["answer"] == first["answer"]
    reasons = [s["step"] for s in second["trace"]]
    assert any("Dairy" in step for step in reasons)
    assert second["evidence"] == first["evidence"]


def test_sections_reach_the_client(client):
    done = stream(client, "low stock in Dairy and total value of Beverages")[-1]
    assert [s["title"] for s in done["sections"]] == ["Low stock in Dairy", "Total value of Beverages"]
    # 200 water at 8.99
    assert "1,798.00" in done["sections"][1]["text"]


def test_follow_up_is_not_served_from_cache(client):
    ask = "what about Beverages?"
    dairy = stream(client, ask, [{"role": "user", "content": "total value of Dairy"}])[-1]
    stock = stream(client, ask, [{"role": "user", "content": "how many products are in Dairy"}])[-1]
    assert "1,798.00" in dairy["answer"]
    assert stock["answered_by"] != "cache" and stock["answer"] != dairy["answer"]


def test_router_word_never_reaches_the_screen(client, monkeypatch):
    script(monkeypatch, AIMessage(content="Keep the milk cold."))
    events = stream(client, "any wisdom for a rainy morning")
    assert shown_text(events) == "Keep the milk cold."
    assert "KNOWLEDGE" not in "".join(e.get("content", "") for e in events)


def test_note_before_a_tool_call_is_cleared(client, monkeypatch):
    script(
        monkeypatch,
        AIMessage(
            content="Let me check.",
            tool_calls=[{"name": "query_inventory", "id": "t1",
                         "args": {"category": "Beverages", "measure": "value", "calculate": "total"}}],
        ),
        AIMessage(content="Beverages hold 1,798.00, so a rainy week won't hurt."),
    )
    events = stream(client, "any wisdom for a rainy morning")
    assert shown_text(events).startswith("Beverages hold 1,798.00")
    done = events[-1]
    tool = next(s for s in done["trace"] if s["kind"] == "tool")
    assert "Beverages" in tool["detail"]
    assert "Double-check" not in done["answer"]


def test_invented_figure_is_sent_back_once(client, monkeypatch):
    script(
        monkeypatch,
        AIMessage(content="You will make 45,321 this week."),
        AIMessage(content="I can't predict that from your records."),
    )
    events = stream(client, "any wisdom for a rainy morning")
    done = events[-1]
    assert done["answer"].startswith("I can't predict that")
    assert "45,321" not in shown_text(events)
    assert any("45,321" in (s.get("detail") or "") for s in done["trace"])


def test_a_new_build_does_not_serve_the_old_builds_answers(client, monkeypatch):
    import cache

    ask = "low stock in Dairy"
    stream(client, ask)
    assert stream(client, ask)[-1]["answered_by"] == "cache"
    monkeypatch.setattr(cache, "CODE_VERSION", "the next build")
    assert stream(client, ask)[-1]["answered_by"] == "deterministic"


def test_a_failed_answer_is_not_remembered(client, monkeypatch):
    ask = "any wisdom for a rainy morning"
    script(monkeypatch)  # no replies: the first model call fails
    assert stream(client, ask)[-1]["answered_by"] == "fallback"
    script(monkeypatch, AIMessage(content="Keep the milk cold."))
    assert stream(client, ask)[-1]["answer"].startswith("Keep the milk cold.")


def test_below_its_minimum_is_not_called_healthy(client):
    visual = stream(client, "how many Fresh Apples do i have")[-1]["visual"]
    assert visual["stock"] == 15 and visual["threshold"] == 50
    assert visual["status_label"] == "Low stock"


def test_thinking_step_starts_active_and_ends_done(client, monkeypatch):
    script(monkeypatch, AIMessage(content="Keep the milk cold."))
    events = stream(client, "any wisdom for a rainy morning")
    think = [e for e in events if e["type"] == "step" and e["kind"] == "think"]
    assert [e["status"] for e in think] == ["active", "done"]
    assert think[0]["id"] == think[1]["id"] and "ms" in think[1]
