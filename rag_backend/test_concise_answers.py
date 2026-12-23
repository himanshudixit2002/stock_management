"""Answers are spoken in a shop: the first line has to be the whole answer."""

import testkit  # sets OFFLINE_MODE

import asyncio
import re

import llm as llm_factory
import pytest
from fastapi.testclient import TestClient
from facts import fact_store
from graph import rag_pipeline

import main
import test_reasoner as shop

CID = "concise_test"
MAX_WORDS = 30


@pytest.fixture()
def facts():
    return testkit.seed(
        [dict(p) for p in shop.PRODUCTS],
        company_id=CID,
        batches=shop.BATCHES,
        invoices=shop.INVOICES,
        transactions=shop.TRANSACTIONS,
    )


def ask(facts, question, session="concise"):
    return asyncio.run(
        rag_pipeline.ainvoke(
            {
                "question": question, "retries": 0, "history": [], "company_id": CID,
                "business_type": "retail_store", "session_id": session, "facts": facts,
                "permissions": {"*"}, "client_actions": True,
            }
        )
    )


def first_line(text):
    """The first paragraph that is not a heading, as someone would hear it."""
    paragraph = next(p for p in text.split("\n\n") if not p.startswith("#"))
    return re.sub(r"[*_`]", "", paragraph)


# Each question, and what has to be in the first line for it to be an answer.
QUESTIONS = [
    ("what is running low", ["Amul Butter", "Amul Milk"]),
    ("low stock dikhao", ["Amul Butter", "kam"]),
    ("what should I reorder", ["Amul Milk", "34"]),
    ("what should I buy today", ["Amul Butter", "20"]),
    ("total stock value", ["24,815"]),
    ("which products are my best sellers", ["Amul Milk", "18"]),
    ("what is selling well", ["Amul Milk"]),
    ("give me a stock snapshot", ["8 products", "24,815"]),
    ("how many products do I have", ["8 products"]),
    ("stock kitna hai", ["8 products"]),
    ("what is expiring soon", ["Amul Milk", "3 days"]),
    ("what stock hasn't sold in 60 days", ["Tata Salt", "5,478"]),
    ("how many units of Amul Milk 1L", ["6", "Amul Milk"]),
    ("who owes me money", ["Sharma Traders", "12,500"]),
    ("what runs out first", ["Amul Milk", "30 days"]),
    ("show low-margin items", ["Aashirvaad Atta", "14.3%"]),
    ("how do I grow my business", ["Amul Butter"]),
    ("hello", ["Nova"]),
    ("what can you do", ["Nova"]),
    ("thanks", [""]),
]


@pytest.mark.parametrize("question,said", QUESTIONS)
def test_first_line_is_the_answer(facts, question, said):
    state = ask(facts, question)
    heard = first_line(state["generation"])
    for part in said:
        assert part in heard, heard
    assert len(heard.split()) <= MAX_WORDS, heard
    assert "|" not in heard, heard


def test_everyday_questions_do_not_wait_for_a_model(facts):
    for question, _ in QUESTIONS:
        assert ask(facts, question)["answered_by"] == "deterministic", question


def test_what_is_out_does_not_list_what_is_low(facts):
    text = ask(facts, "what is out of stock")["generation"]
    assert "Amul Butter" in text
    assert "Amul Milk" not in text


def test_talk_carries_no_stock_warning(facts):
    for question in ("thanks", "what can you do", "bye"):
        assert "Heads-up" not in ask(facts, question)["generation"], question


def test_a_change_is_said_before_it_is_confirmed(facts):
    preview = first_line(ask(facts, "add 25 units of Amul Butter 500g", "write")["generation"])
    assert "25" in preview and "Amul Butter" in preview
    assert preview.endswith("?")


def test_flash_answers_without_a_silent_think(monkeypatch):
    monkeypatch.delenv("FLASH_THINKING_BUDGET", raising=False)
    assert llm_factory.thinking_budget("gemini-2.5-flash") == 0
    assert llm_factory.thinking_budget("gemini-2.5-flash-lite") == 0
    # Pro refuses a budget of zero, so it is left alone.
    assert llm_factory.thinking_budget("gemini-2.5-pro") is None


def test_warm_loads_the_shop_before_the_question(facts):
    client = TestClient(main.app)
    fact_store.bump(CID)
    before = fact_store.stats()["loads"]
    assert client.post("/api/warm", headers=testkit.headers(CID)).json()["status"] == "ready"
    assert fact_store.stats()["loads"] == before + 1
    client.post("/api/chat", json={"question": "what is running low"}, headers=testkit.headers(CID))
    assert fact_store.stats()["loads"] == before + 1


def test_warm_needs_a_workspace():
    assert TestClient(main.app).post("/api/warm").status_code in (400, 401, 403)
