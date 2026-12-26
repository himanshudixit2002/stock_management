"""A device may use so much of Google in a month and no more, whoever signs in on it and however often.

Asha and Ravi work in one shop. ``PHONE`` and ``TILL`` are the names two devices send.
"""

import asyncio
import base64
import json
import os
import subprocess
import sys
import threading
import time
from datetime import datetime

import bill_reader
import httpx
import pytest
import shop_scan
import spending
import workspace_setup
from conftest import saved
from test_model import Google, says, written

import model

PHONE, TILL = "a1b2c3d4e5f60718", "0b9d6a52-7c1e-4a53-9a55-3f1f0a7c2d11"
JPEG = b"\xff\xd8\xff" + b"\x00" * 64
PDF = b"%PDF-1.4\n" + b"\x00" * 64
# Nothing in it is known, so a model has to read it.
HARD = "yaar kuch samajh nahi aa raha dukaan ka"
RUPEE = {"promptTokenCount": 0, "candidatesTokenCount": 3306}        # one, at the quick model's price


@pytest.fixture(autouse=True)
def limit(monkeypatch):
    monkeypatch.setattr(spending, "DEVICE_RUPEES", 100.0)
    monkeypatch.setattr(spending, "PERSON_RUPEES", 300.0)
    shop_scan.reset()                    # a photo that was read before is not read again


@pytest.fixture
def google(monkeypatch):
    model.stand_in(None)
    monkeypatch.setenv("GEMINI_API_KEY", "a-key-for-tests-that-opens-nothing")

    def put(*replies):
        made = Google(*replies)
        transport = httpx.MockTransport(made)
        monkeypatch.setattr(model, "_async_client", lambda: httpx.AsyncClient(transport=transport))
        monkeypatch.setattr(model, "_client", httpx.Client(transport=transport))
        return made

    return put


@pytest.fixture
def shop(api, cloud):
    cloud.open("asha_shop", saved("Tea", 40, 100, 60), saved("Salt", 3, 20, 15))
    cloud.member("asha_shop", "asha", role="owner")
    cloud.member("asha_shop", "ravi", role="admin")
    return cloud


def send(api, path, who="asha", device=PHONE, **body):
    return api.client.post(path, json=body, headers=api.headers(who, "asha_shop", device))


def ask(api, who="asha", device=PHONE, question=HARD):
    reply = send(api, "/api/chat", who, device, question=question)
    assert reply.status_code == 200, reply.text
    return reply.json()


def sums(cloud, kind):
    """What the database says for each device, or each person."""
    return [round(d["rupees"], 3) for p, d in cloud.docs.items() if p.startswith("ai_spending/") and f"_{kind}_" in p]


def spent(cloud, amount, device=PHONE, who="asha"):
    """[amount] was used before, as another server or an earlier day wrote it down."""
    spending.pay_by(who, device)
    payer = spending._payer.get()
    for name in (payer.device, payer.person):
        cloud.docs[f"ai_spending/{name}"] = {"rupees": amount}
    spending.forget()


# ---------------------------------------------------------------------------
# What a call costs
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("name, usage, dollars", [
    ("gemini-3.5-flash-lite", {"promptTokenCount": 1_000_000}, 0.33),
    ("gemini-3.5-flash-lite", {"candidatesTokenCount": 600_000, "thoughtsTokenCount": 400_000}, 2.75),
    ("gemini-3.5-flash", {"promptTokenCount": 1_000_000, "candidatesTokenCount": 1_000_000}, 11.55),
    ("gemini-3.5-flash-lite-002", {"promptTokenCount": 1_000_000}, 0.33),
    ("gemini-3.5-flash-lite", {"promptTokenCount": 1_000_000, "cachedContentTokenCount": 1_000_000}, 0.033),
    ("gemini-9-ultra", {"promptTokenCount": 1_000_000}, 1.65),                       # not in the list: as the dearest
    ("gemini-3.5-flash-lite", {}, 0), ("gemini-3.5-flash-lite", {"promptTokenCount": None}, 0),
])
def test_a_call_costs_what_google_asks(name, usage, dollars):
    assert spending.rupees(name, usage) == pytest.approx(dollars * spending.RUPEES_PER_DOLLAR)


# ---------------------------------------------------------------------------
# Everything that costs something is counted
# ---------------------------------------------------------------------------

PHOTO = {"data": base64.b64encode(JPEG).decode()}
COSTS = {
    "/api/chat": {"question": HARD},
    "/api/chat/stream": {"question": HARD},
    "/api/setup/plan": {"description": "I sell tea and salt in Nagpur"},
    "/api/setup/chat": {"message": "we give credit to some people"},
    "/api/bills/scan": {"file_base64": PHOTO["data"], "mime_type": "image/jpeg"},
    "/api/products/scan": {"photos": [PHOTO]},
}


@pytest.mark.parametrize("path", COSTS)
def test_whatever_asks_google_is_counted_for_the_device_and_the_person(api, shop, google, path):
    asked = google(says("{}", **RUPEE)).asked
    send(api, path, **COSTS[path])
    assert asked, "Google was not asked: this proves nothing"
    assert sums(shop, "device") == sums(shop, "person") == [pytest.approx(len(asked), abs=0.01)]


@pytest.mark.parametrize("path", COSTS)
def test_when_it_is_used_up_google_is_not_asked(api, shop, google, path):
    spent(shop, 100)
    asked = google(says("{}", **RUPEE)).asked
    reply = send(api, path, **COSTS[path])
    assert not asked and sums(shop, "device") == [100]
    assert reply.status_code == (200 if "chat" in path and "setup" not in path else 503 if "setup" in path else 429)


def paid(*_, **__):
    """What the device of this test is known to have used."""
    return spending._spent(spending._payer.get().device)


async def listen():
    return "".join([words async for words in model.stream("advice", "Help.", [{"text": "hello"}])])


WAYS = {
    "ask": lambda: model.ask("bill", "Read.", [{"text": "hello"}], model=model.STRONG),
    "ask_async": lambda: asyncio.run(model.ask_async("setup", "Read.", [{"text": "hello"}])),
    "stream": lambda: asyncio.run(listen()),
}


@pytest.mark.parametrize("way", WAYS)
def test_every_way_of_asking_is_counted_and_stops(cloud, google, monkeypatch, way):
    """By its own calls, with nothing forgotten in between."""
    asked = google(*[written("Hello.") if way == "stream" else says("{}")]).asked
    spending.pay_by("asha", PHONE)
    WAYS[way]()
    one = paid()
    # 100 tokens in and 7 out, by the price of the model that was asked.
    price_in, price_out = spending._PRICES[model.STRONG if way == "ask" else model.QUICK]
    assert one == pytest.approx((100 * price_in + 7 * price_out) / 1e6 * spending.RUPEES_PER_DOLLAR)
    monkeypatch.setattr(spending, "DEVICE_RUPEES", one * 2.5)
    WAYS[way](), WAYS[way]()
    with pytest.raises(model.ModelError, match="used_up"):
        WAYS[way]()
    assert len(asked) == 3 and sums(cloud, "device") == [pytest.approx(one * 3, abs=0.001)]


def test_a_spare_model_is_counted_by_its_own_price(cloud, google):
    google(httpx.Response(429, text="too many"), says("{}"))
    spending.pay_by("asha", PHONE)
    WAYS["ask_async"]()
    assert paid() == pytest.approx(spending.rupees(model.SPARES[0], {"promptTokenCount": 100, "candidatesTokenCount": 7}))


@pytest.mark.parametrize("trouble, counted", [
    (httpx.ReadTimeout("slow"), True), (httpx.RemoteProtocolError("hung up"), True), (httpx.ReadError("cut off"), True),
    (httpx.ConnectTimeout("no way there"), False), (httpx.ConnectError("no way there"), False), (httpx.WriteTimeout("half sent"), False),
])
@pytest.mark.parametrize("way", WAYS)
def test_an_answer_that_never_came_is_counted_if_it_was_asked_for(cloud, google, way, trouble, counted):
    """Google writes on and is paid. Otherwise files made to be slow would be free."""
    google(trouble)
    spending.pay_by("asha", PHONE)
    with pytest.raises(model.ModelError):
        WAYS[way]()
    assert (paid() > 0) is counted


@pytest.mark.parametrize("path, seconds", [("/api/setup/plan", "TIMEOUT_SECONDS"), ("/api/setup/chat", "CHAT_TIMEOUT_SECONDS")])
def test_a_setup_talk_that_gave_up_is_counted(api, shop, google, monkeypatch, path, seconds):
    """It stops waiting before the door to Google does."""
    async def slow(_):
        await asyncio.sleep(5)

    google(says("{}"))
    monkeypatch.setattr(model, "_async_client", lambda: httpx.AsyncClient(transport=httpx.MockTransport(slow)))
    monkeypatch.setattr(workspace_setup, seconds, 0.1)
    assert send(api, path, **COSTS[path]).status_code == 504
    assert sums(shop, "device")[0] > 0


def test_what_is_guessed_for_an_answer_that_never_came():
    def tokens(kind, size=1000, seconds=0.0):
        return spending.unseen([{"parts": [{"inlineData": {"mimeType": kind, "data": "x" * size}}]}], seconds, 500)

    assert tokens("image/jpeg")["promptTokenCount"] == 1200 and tokens("application/pdf")["promptTokenCount"] == bill_reader.MAX_TOKENS
    assert tokens("audio/mp4", 60_000)["promptTokenCount"] == 60 * 32, "a minute, recorded as thinly as can be"
    assert [tokens("image/jpeg", seconds=s)["candidatesTokenCount"] for s in (0, 1, 60)] == [0, 200, 500]


def test_the_second_look_at_a_bill_is_counted_and_can_be_stopped(cloud, google, monkeypatch):
    """The rows do not make the total, so the dearer model looks again, unless there is nothing left."""
    bill = says(json.dumps({"cols": ["Item", "Qty", "Rate", "Amount"], "supplier": "Om Sai", "total": 999, "rows": [{"n": "Tea", "qty": 2, "rate": 10, "amount": 20}]}))
    page = [bill_reader.page(JPEG)]
    asked = google(bill)
    spending.pay_by("asha", PHONE)
    bill_reader.read(page)
    assert asked.models == [model.QUICK, model.STRONG]
    both = {"promptTokenCount": 100, "candidatesTokenCount": 7}
    assert paid() == pytest.approx(spending.rupees(model.QUICK, both) + spending.rupees(model.STRONG, both))
    monkeypatch.setattr(spending, "DEVICE_RUPEES", paid() + 1e-6)
    asked.asked.clear()
    assert bill_reader.read(page).supplier == "Om Sai" and asked.models == [model.QUICK]


def test_the_sums_are_not_done_where_everybody_waits(cloud, google, monkeypatch):
    """The database takes a moment, and on the event loop nobody else would be answered meanwhile."""
    google(says("{}"))
    where = []
    monkeypatch.setattr(spending, "count", lambda *_: where.append(threading.current_thread()))
    monkeypatch.setattr(spending, "stopped", lambda _: where.append(threading.current_thread()))
    WAYS["ask_async"]()
    assert len(where) == 2 and threading.current_thread() not in where


def test_a_google_that_was_never_reached_costs_nothing(api, shop, google):
    google(httpx.ConnectTimeout("no way there"))
    ask(api)
    assert not sums(shop, "device")


# ---------------------------------------------------------------------------
# What somebody sees then
# ---------------------------------------------------------------------------


def test_nova_says_so_and_when_it_starts_again(api, shop, google, monkeypatch):
    monkeypatch.setattr(spending, "_now", lambda: datetime(2026, 12, 25, tzinfo=spending._IST))
    spent(shop, 100)
    google(says("{}"))
    reply = ask(api)
    assert "**1 January**" in reply["answer"] and "minute" not in reply["answer"] and reply["suggestions"]


def test_what_needs_no_model_still_works(api, shop, google):
    spent(shop, 100)
    google(says("{}"))
    assert "40" in ask(api, question="tea kitna hai")["answer"]


def test_a_bill_and_a_shelf_say_so_too(api, shop, google):
    spent(shop, 100)
    google(says("{}"))
    bill, shelf = (send(api, path, **COSTS[path]).json()["detail"] for path in ("/api/bills/scan", "/api/products/scan"))
    assert (bill["error"], shelf["error"]) == ("used_up", "monthly_limit")
    assert all(f"It starts again on {spending.starts_again()}" in said["message"] for said in (bill, shelf))
    assert shop_scan.photos_left("asha_shop") == shop_scan.MONTHLY_PHOTOS, "the photo was given back"


def test_one_that_used_it_up_does_not_stop_the_others(api, shop, google):
    """Three failures in a row, and nobody is served for a minute. This is no failure."""
    spent(shop, 100)
    asked = google(says('{"lang": "en", "asks": []}', **RUPEE)).asked
    for _ in range(model.GIVE_UP_AFTER + 1):
        ask(api)
    assert not asked
    ask(api, "ravi", TILL)
    assert asked


# ---------------------------------------------------------------------------
# Which device, and whose
# ---------------------------------------------------------------------------


def works(api, asked, who, device):
    before = len(asked)
    ask(api, who, device)
    return len(asked) > before


def test_another_login_on_the_same_phone_gets_no_more(api, shop, google):
    spent(shop, 100)
    asked = google(says("{}")).asked
    assert not works(api, asked, "asha", PHONE) and not works(api, asked, "ravi", PHONE)
    assert works(api, asked, "asha", TILL), "her other device has its own"


def test_a_new_name_for_every_question_gets_only_so_far(api, shop, google):
    spent(shop, 100)
    asked = google(says("{}", promptTokenCount=0, candidatesTokenCount=3306 * 50)).asked
    got = sum(works(api, asked, "asha", f"made-up-name-{n}") for n in range(8))
    assert got == 4 and sums(shop, "person") == [pytest.approx(300, abs=0.1)]


@pytest.mark.parametrize("name", ["", "short", "x" * 81, "with a space", "../../etc/passwd"])
def test_without_a_proper_name_it_is_counted_by_person(api, shop, google, name):
    """Apps from before send none."""
    spent(shop, 100, device="")
    asked = google(says("{}")).asked
    assert not works(api, asked, "asha", name) and works(api, asked, "ravi", name)


def test_no_name_of_a_person_or_a_device_is_written_down(api, shop, google):
    google(says("{}", **RUPEE))
    ask(api)
    kept = str({p: d for p, d in shop.docs.items() if p.startswith("ai_spending/")})
    assert "rupees" in kept and "asha" not in kept and PHONE not in kept


def test_the_platform_admin_has_no_limit(api, shop, google):
    """So that the live server can be tried out."""
    shop.docs["superAdmins/asha"] = {}
    spent(shop, 5000)
    asked = google(says("{}", **RUPEE)).asked
    assert works(api, asked, "asha", PHONE) and sums(shop, "device") == [5000]


# ---------------------------------------------------------------------------
# Time, and a database that is away
# ---------------------------------------------------------------------------


def test_a_new_month_starts_at_nothing(api, shop, google, monkeypatch):
    at = datetime(2026, 12, 31, 23, 59, tzinfo=spending._IST)
    monkeypatch.setattr(spending, "_now", lambda: at)
    spent(shop, 100)
    asked = google(says("{}")).asked
    assert not works(api, asked, "asha", PHONE)
    monkeypatch.setattr(spending, "_now", lambda: datetime(2027, 1, 1, 0, 1, tzinfo=spending._IST))
    assert works(api, asked, "asha", PHONE)


@pytest.mark.parametrize("day, said", [((2026, 12, 31), "1 January"), ((2027, 1, 31), "1 February"), ((2028, 2, 29), "1 March")])
def test_the_day_it_starts_again(monkeypatch, day, said):
    monkeypatch.setattr(spending, "_now", lambda: datetime(*day, tzinfo=spending._IST))
    assert spending.starts_again() == said


def test_a_server_that_was_started_again_remembers(api, shop, google):
    google(says("{}", promptTokenCount=0, candidatesTokenCount=3306 * 101))
    ask(api)
    spending.forget()
    asked = google(says("{}")).asked
    assert not works(api, asked, "asha", PHONE)


def test_what_another_server_wrote_down_is_seen_within_a_minute(api, shop, google, monkeypatch):
    asked = google(says("{}")).asked
    assert works(api, asked, "asha", PHONE)
    for path, doc in shop.docs.items():
        if path.startswith("ai_spending/"):
            doc["rupees"] = 100
    assert works(api, asked, "asha", PHONE), "not looked at again yet"
    later = time.monotonic() + spending.FRESH_SECONDS
    monkeypatch.setattr(spending.time, "monotonic", lambda: later)
    assert not works(api, asked, "asha", PHONE)


def test_a_sum_that_could_not_be_saved_goes_along_with_the_next(api, shop, google):
    google(says("{}", **RUPEE))
    shop.goes_wrong = {n: "before" for n in range(1, 30)}
    ask(api)
    owed = len(sums(shop, "device"))
    shop.goes_wrong = {}
    ask(api)
    assert not owed and sums(shop, "device") == [pytest.approx(2, abs=0.01)]


def test_a_sum_that_cannot_be_read_stops_nobody_and_is_read_later(api, shop, google):
    spent(shop, 100)
    asked = google(says("{}")).asked
    shop.broken = {"ai_spending"}
    assert works(api, asked, "asha", PHONE)
    shop.broken = set()
    assert not works(api, asked, "asha", PHONE)


# ---------------------------------------------------------------------------
# Where there is a limit at all
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("env, device, person", [
    ({}, 0, 0), ({"K_SERVICE": "rag-backend"}, 100, 300), ({"FLY_APP_NAME": "nova"}, 100, 300),
    ({"AI_RUPEES_PER_DEVICE": "5"}, 5, 15), ({"AI_RUPEES_PER_DEVICE": "5", "AI_RUPEES_PER_PERSON": "0"}, 5, 0), ({"K_SERVICE": "rag-backend", "AI_RUPEES_PER_DEVICE": "0"}, 0, 0),
])
def test_there_is_none_on_a_developers_machine(env, device, person):
    clean = {k: v for k, v in os.environ.items() if k not in {"K_SERVICE", "FLY_APP_NAME", "AI_RUPEES_PER_DEVICE", "AI_RUPEES_PER_PERSON"}}
    said = subprocess.run([sys.executable, "-c", "import spending as s; print(s.DEVICE_RUPEES, s.PERSON_RUPEES)"], env={**clean, **env},
                          cwd=os.path.dirname(spending.__file__), capture_output=True, text=True, check=True).stdout
    assert [float(n) for n in said.split()] == [device, person]


def test_a_person_can_be_left_without_a_limit(api, shop, google, monkeypatch):
    monkeypatch.setattr(spending, "PERSON_RUPEES", 0.0)
    spent(shop, 100)
    asked = google(says("{}")).asked
    assert not works(api, asked, "asha", PHONE) and works(api, asked, "asha", TILL)


def test_without_a_limit_nothing_is_looked_at_or_written(api, shop, google, monkeypatch):
    monkeypatch.setattr(spending, "DEVICE_RUPEES", 0.0)
    asked = google(says("{}", **RUPEE)).asked
    ask(api)
    assert asked and not [p for p in [*shop.docs, *shop.looked_at] if p.startswith(("ai_spending", "superAdmins"))]


def test_a_browser_may_send_the_name(api):
    reply = api.client.options("/api/chat", headers={"Origin": "https://smartshelfkart.com", "Access-Control-Request-Method": "POST", "Access-Control-Request-Headers": "x-device-id"})
    assert reply.status_code == 200


# ---------------------------------------------------------------------------
# A file of a thousand pages
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("tokens, may, code", [
    (560, True, "unreadable"), (bill_reader.MAX_TOKENS, True, "unreadable"), (bill_reader.MAX_TOKENS + 1, False, "too_many_pages"),
    (None, False, "model_unavailable"),                                    # nobody can say how long it is
])
def test_a_pdf_that_is_too_long_is_not_read(google, monkeypatch, tokens, may, code):
    asked = google(says("{}")).asked
    monkeypatch.setattr(model.httpx, "post", lambda *_, **__: httpx.Response(200, json={"totalTokens": tokens}) if tokens else httpx.Response(500, text="no"))
    with pytest.raises(bill_reader.BillError) as trouble:
        bill_reader.read([bill_reader.page(PDF)])
    assert trouble.value.code == code and bool(asked) is may
