"""The phone got no answer, and sends the same line again.

The first may have arrived all the same. Then a second "haan" would be a yes to whatever
came after it, and "38", the price, would become the number of pieces.
"""

import asyncio

import chat_api
import pytest
from conftest import moved, saved
from facts import fact_store

SHOP = "asha_shop"


@pytest.fixture(autouse=True)
def nothing_asked_yet():
    chat_api._asked.clear()


@pytest.fixture
def shop(api, cloud):
    cloud.open(SHOP, saved("Tea", 40, 100, 60), saved("Salt", 3, 20, 15), transactions=[moved("salt", 2, days=d) for d in range(1, 30)], company={"settings": {"locations": ["Shop"]}})
    cloud.member(SHOP, "asha", role="owner")
    cloud.member(SHOP, "ravi", role="owner")
    return cloud


def tea(cloud):
    return cloud.rows(SHOP, "products")["tea"]["quantity"]


def test_a_yes_that_is_sent_again_is_answered_again_and_done_once(shop, api):
    api.ask("asha", SHOP, "20 tea aa gaye", session_id="s", request_id="q1")
    first = api.ask("asha", SHOP, "haan", session_id="s", request_id="q2")
    again = api.ask("asha", SHOP, "haan", session_id="s", request_id="q2")
    assert tea(shop) == 60 and again["answer"] == first["answer"] and again["executed_actions"]


def test_it_is_no_yes_to_the_card_that_came_after_it(shop, api):
    """Two things in one line: the second card is up as soon as the first is done."""
    api.ask("asha", SHOP, "20 tea aa gaye", session_id="s", request_id="q1")
    done = api.ask("asha", SHOP, "haan", session_id="s", request_id="q2")
    api.ask("asha", SHOP, "5 salt aa gaye", session_id="s", request_id="q3")
    assert api.ask("asha", SHOP, "haan", session_id="s", request_id="q2")["answer"] == done["answer"]
    assert shop.rows(SHOP, "products")["salt"]["quantity"] == 3


def test_the_same_words_asked_afresh_are_a_new_question(shop, api):
    for n in range(2):
        api.ask("asha", SHOP, "20 tea aa gaye", session_id="s", request_id=f"a{n}")
        api.ask("asha", SHOP, "haan", session_id="s", request_id=f"b{n}")
    assert tea(shop) == 80


def test_an_app_that_sends_no_id_is_answered_every_time(shop, api):
    api.ask("asha", SHOP, "20 tea aa gaye", session_id="s")
    api.ask("asha", SHOP, "haan", session_id="s")
    shop.docs[f"companies/{SHOP}/products/tea"]["quantity"] = 7
    fact_store.bump(SHOP)
    assert "7" in api.ask("asha", SHOP, "tea kitna hai", session_id="s")["answer"] and not chat_api._asked


def test_an_id_belongs_to_one_person_in_one_talk(shop, api):
    assert "40" in api.ask("asha", SHOP, "tea kitna hai", session_id="s", request_id="q")["answer"]
    assert "3" in api.ask("ravi", SHOP, "salt kitna hai", session_id="s", request_id="q")["answer"]
    assert "3" in api.ask("asha", SHOP, "salt kitna hai", session_id="t", request_id="q")["answer"]


def test_the_stream_breaks_and_the_plain_way_gets_the_same_reply(shop, api):
    streamed = api.stream("asha", SHOP, "tea kitna hai", session_id="s", request_id="q")[-1]
    plain = api.ask("asha", SHOP, "tea kitna hai", session_id="s", request_id="q")
    assert plain["answer"] == streamed["answer"]
    words = [e for e in api.stream("asha", SHOP, "tea kitna hai", session_id="s", request_id="q") if e["type"] == "delta"]
    assert "".join(e["content"] for e in words) == plain["answer"]


def test_both_at_the_same_time_are_one_piece_of_work(shop, api, monkeypatch):
    import httpx

    began = []
    real = chat_api.nova.turn

    async def slow(line, facts, emit=lambda event: None):
        began.append(line.text)
        await asyncio.sleep(0.05)
        return await real(line, facts, emit)

    monkeypatch.setattr(chat_api.nova, "turn", slow)

    async def both():
        async with httpx.AsyncClient(transport=httpx.ASGITransport(app=api.app), base_url="http://test") as client:
            body = {"question": "20 tea aa gaye", "client_actions": True, "session_id": "s", "request_id": "q"}
            return await asyncio.gather(*(client.post("/api/chat", json=body, headers=api.headers("asha", SHOP)) for _ in range(2)))

    one, two = asyncio.run(both())
    assert began == ["20 tea aa gaye"] and one.json()["pending_action"]["action_id"] == two.json()["pending_action"]["action_id"]


def test_what_went_wrong_is_tried_again(shop, api, monkeypatch):
    real, tries = chat_api.nova.turn, []

    async def first_fails(*a, **k):
        tries.append(1)
        if len(tries) == 1:
            raise RuntimeError("away")
        return await real(*a, **k)

    monkeypatch.setattr(chat_api.nova, "turn", first_fails)
    body = {"question": "tea kitna hai", "session_id": "s", "request_id": "q"}
    assert api.client.post("/api/chat", json=body, headers=api.headers("asha", SHOP)).status_code == 500
    assert "40" in api.ask("asha", SHOP, "tea kitna hai", session_id="s", request_id="q")["answer"]


def test_only_so_many_are_kept(shop, api, monkeypatch):
    monkeypatch.setattr(chat_api, "KEPT", 3)
    for n in range(6):
        api.ask("asha", SHOP, "tea kitna hai", session_id="s", request_id=str(n))
    assert len(chat_api._asked) == 3
