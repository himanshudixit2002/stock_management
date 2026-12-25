"""Trying out every feature costs nothing.

The way to Google is a made-up one here that writes down whether it was used. In these tests
it must not be, except where a customer's own app asks the hosted server.
"""

import base64
import json
import re

import httpx
import practice
import pytest
import shop_scan
import spending
import voice_cloud
from conftest import saved, words_of
from evals import exam, setup_talk
from facts import fact_store
from test_model import Google, says
from test_shop_scan import WAV
from test_spending import COSTS, HARD, JPEG, PDF, PHONE
from test_voice import tone

import model

CATALOG = [saved("Maggi Noodles 70g", 48, 14, 12), saved("Parle-G 100g", 60, 10, 8), saved("Tata Salt 1kg", 5, 28, 24)]


@pytest.fixture
def google(monkeypatch):
    """Everything is there to ask Google with: a key, a voice, and a way."""
    model.stand_in(None)
    monkeypatch.setenv("GEMINI_API_KEY", "a-key-for-tests-that-opens-nothing")
    monkeypatch.setenv("NOVA_CLOUD_VOICE", "Sulafat")
    made = Google(says('{"lang": "en", "asks": []}'))
    transport = httpx.MockTransport(made)
    monkeypatch.setattr(model, "_async_client", lambda: httpx.AsyncClient(transport=transport))
    monkeypatch.setattr(model, "_client", httpx.Client(transport=transport))
    monkeypatch.setattr(model.httpx, "post", lambda *_, **__: made.asked.append("counted") or httpx.Response(200, json={"totalTokens": 5}))
    monkeypatch.setattr(voice_cloud, "_ask_google", lambda *_: made.asked.append("spoken") or iter([tone(600)]))
    shop_scan.reset()
    return made


@pytest.fixture
def by_hand(monkeypatch):
    """A server started on somebody's own computer."""
    monkeypatch.delenv("AI_REAL")


@pytest.fixture
def hosted(monkeypatch):
    monkeypatch.delenv("AI_REAL")
    monkeypatch.setattr(practice, "HOSTED", True)
    monkeypatch.setattr(spending, "DEVICE_RUPEES", 100.0)
    monkeypatch.setattr(spending, "PERSON_RUPEES", 300.0)


@pytest.fixture
def shop(api, cloud):
    cloud.open("asha_shop", *CATALOG)
    cloud.member("asha_shop", "asha", role="owner")
    return cloud


def send(api, path, device=PHONE, **body):
    return api.client.post(path, json=body, headers=api.headers("asha", "asha_shop", device))


def file(data, mime="image/jpeg"):
    return {"file_base64": base64.b64encode(data).decode(), "mime_type": mime}


# ---------------------------------------------------------------------------
# Google is not asked
# ---------------------------------------------------------------------------

EVERYTHING = {**COSTS, "/api/speak": {"text": "Hello there"}, "/api/voice": {"lines": [{"text": "Hello there"}]}, "/api/bills/scan": file(PDF, "application/pdf")}


@pytest.mark.parametrize("path", EVERYTHING)
def test_a_server_run_by_hand_never_asks_google(api, shop, google, by_hand, path):
    reply = send(api, path, **EVERYTHING[path])
    assert reply.status_code in {200, 204} and not google.asked


@pytest.mark.parametrize("path", EVERYTHING)
def test_an_app_in_debug_never_makes_the_live_server_ask_google(api, shop, google, hosted, path):
    reply = send(api, path, practice.DEVICE, **EVERYTHING[path])
    assert reply.status_code in {200, 204} and not google.asked
    assert not [p for p in shop.docs if p.startswith("ai_spending")], "and it is on nobody's account"


@pytest.mark.parametrize("path", EVERYTHING)
def test_a_customer_always_gets_the_real_one(api, shop, google, hosted, path):
    """Made-up bills in a real shop would be worse than any cost."""
    for device in (PHONE, "", "Practice", "practice-2"):
        google.asked.clear()
        shop_scan.reset()
        voice_cloud._takes.clear()
        reply = send(api, path, device, **EVERYTHING[path])
        assert google.asked and "ractice" not in reply.text, device


def test_there_is_no_other_way_out(by_hand, google):
    with pytest.raises(RuntimeError, match="never asks Google"):
        model._where(model.QUICK, False)


@pytest.mark.parametrize("env, allowed", [("1", True), ("0", False), ("true", False), ("", False)])
def test_only_one_word_lets_a_server_run_by_hand_ask_google(monkeypatch, env, allowed):
    monkeypatch.setenv("AI_REAL", env)
    assert practice.on() is not allowed and model.health()["provider"] != ("practice" if allowed else "vertex")


def test_the_checks_that_ask_the_real_model_do_not_start_by_themselves(by_hand, google, monkeypatch, capsys):
    monkeypatch.setattr("sys.argv", ["setup_talk"])
    assert exam.main(["--live"]) == setup_talk.main() == 2
    assert capsys.readouterr().out.count("AI_REAL=1") == 2 and not google.asked


# ---------------------------------------------------------------------------
# And every feature can be tried
# ---------------------------------------------------------------------------


def test_nova_understands_what_the_real_model_once_read(api, shop, google, by_hand):
    known = next(line for line, form in practice._lines()[1].items() if '"about":"low"' in form and len(line.split()) > 5)
    assert "Tata Salt" in send(api, "/api/chat", question=known).json()["answer"]
    assert "practice" in send(api, "/api/chat", question="xylophone wala quantum bhaiya kya bolte ho").json()["answer"].lower()


def test_another_number_is_never_taken_for_the_one_that_was_said():
    lines = [line for line in practice._lines()[1] if re.search(r"\d", line)]
    other = re.sub(r"\d+", "7919", lines[0])
    assert practice.reply("reader", [{"text": f"THEIR LINE: {json.dumps(lines[0])}"}])
    assert practice.reply("reader", [{"text": f"THEIR LINE: {json.dumps(other)}"}]) is None


def test_advice_and_help_come_in_words(api, shop, google, by_hand):
    advice = "why is maggi low"
    how = next(line for line, form in practice._lines()[1].items() if '"do":"how_to"' in form)
    said = [send(api, "/api/chat", question=q).json() for q in (advice, how)]
    assert words_of(said[0]).startswith("Practice answer") and said[0]["answered_by"] == "llm"
    assert said[1]["answered_by"] == "llm" and said[1]["actions"][0]["open"]


def test_a_bill_is_read_twice_matched_and_put_into_stock(api, shop, google, by_hand):
    calls = model.usage.calls.copy()
    bills = [send(api, "/api/bills/scan", **file(JPEG + bytes([n]))).json() for n in range(6)]
    assert all(b["supplier_name"] == "Practice Traders" and b["adds_up"] and b["line_count"] == 4 for b in bills)
    assert len({b["bill_number"] for b in bills}) == 6
    assert all(model.usage.calls.get(p, 0) > calls.get(p, 0) for p in ("bill", "bill_again", "bill_names"))
    lines = [ln for b in bills for ln in b["lines"]]
    assert {"Maggi Noodles 70g", "Tata Salt 1kg"} <= {(ln.get("matched_product") or {}).get("name") for ln in lines}
    assert any(ln["status"] != "matched" for ln in lines), "and one that is new"


def test_a_pdf_that_is_too_long_can_be_tried_too(api, shop, google, by_hand):
    long = PDF + b"/Type /Page\n" * 40
    assert send(api, "/api/bills/scan", **file(long, "application/pdf")).json()["detail"]["error"] == "too_many_pages"


def test_a_shelf_gives_products_with_what_was_said(api, shop, google, by_hand):
    reply = send(api, "/api/products/scan", photos=[{"data": base64.b64encode(JPEG).decode()}], audio={"data": base64.b64encode(WAV).decode()}).json()
    first = reply["items"][0]
    assert len(reply["items"]) == 3 and reply["heard"]
    assert (first["price"], first["price_sure"], first["quantity"], first["quantity_sure"]) == (10, True, 24, True)
    assert all(i["mrp"] and i["box"] and i["name_clear"] for i in reply["items"])
    assert reply["photos_left"] == shop_scan.MONTHLY_PHOTOS, "the shop's real photos are still there"


def test_the_setup_talk_understands_what_owners_once_said(api, shop, google, by_hand):
    plan = send(api, "/api/setup/plan", description="medicines and tablets, a pharmacy").json()
    assert plan["business_type"] == "pharmacy" and plan["needs"]
    said = send(api, "/api/setup/chat", message="hamare yaha koi khate wala nahi hai", asking="credit").json()
    assert said["answer"] is False
    assert "practice" in send(api, "/api/setup/chat", message="kuch bhi naya sa jawab").json()["reply"]


# ---------------------------------------------------------------------------
# Nothing of it stays
# ---------------------------------------------------------------------------


def test_real_shops_learn_nothing_from_it(api, shop, google, hosted):
    """What a sentence means is kept for every shop at once."""
    line = next(line for line, form in practice._lines()[1].items() if '"about":"low"' in form and not re.search(r"\d", line) and len(line.split()) > 5)
    send(api, "/api/chat", practice.DEVICE, question=line)
    assert not google.asked
    send(api, "/api/chat", PHONE, question=line)
    assert google.asked


def test_the_same_photo_is_looked_at_for_a_customer(api, shop, google, hosted):
    photo = {"photos": [{"data": base64.b64encode(JPEG).decode()}]}
    send(api, "/api/products/scan", practice.DEVICE, **photo)
    assert not google.asked
    send(api, "/api/products/scan", PHONE, **photo)
    assert google.asked


def test_the_limit_can_be_tried_out_for_nothing(api, shop, google, by_hand, monkeypatch):
    monkeypatch.setattr(spending, "DEVICE_RUPEES", 0.05)
    codes = [send(api, "/api/bills/scan", **file(JPEG + bytes([n]))).status_code for n in range(4)]
    assert codes[0] == 200 and codes[-1] == 429 and not google.asked
    assert "used up" in send(api, "/api/chat", question=HARD).json()["answer"] or "poora" in send(api, "/api/chat", question=HARD).json()["answer"]
    assert fact_store.get("asha_shop").products, "the shop itself is untouched"
