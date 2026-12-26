"""The server as a phone reaches it: who may come in, what they get, and in which order.

Everything written here goes past the database's own security rules, so this door is the only
one there is. A token says who somebody is (``Bearer asha``), the header says for which shop.
"""

import json

import auth
import pytest
from conftest import ago, bill, card_of, customers, everything, moved, saved, sold, words_of
from facts import fact_store

import model
import nova

ADD_TEA = "20 tea aa gaye"


@pytest.fixture
def shops(api, cloud):
    """Two shops. Asha owns one, Ravi helps there, and Bala owns the other."""
    cloud.open(
        "asha_shop", saved("Tea", 40, 100, 60), saved("Salt", 3, 20, 15), customers=customers("Meena"), invoices=[bill(sold("tea", 1, 640, 60), to="Meena", paid=0, days=3)],
        transactions=[moved("tea", 2, days=d) for d in range(1, 30)], company={"settings": {"locations": ["Shop"]}},
    )
    cloud.open("bala_shop", saved("Gold Ring", 7, 88888), customers=customers("Secret Buyer"), invoices=[bill(sold("gold_ring", 1, 88888), to="Secret Buyer", paid=0)])
    cloud.member("asha_shop", "asha", role="owner")
    cloud.member("asha_shop", "ravi", "canStockIn")
    cloud.member("bala_shop", "bala", role="admin")
    return cloud


def tea(cloud):
    return cloud.rows("asha_shop", "products")["tea"]["quantity"]


# ---------------------------------------------------------------------------
# Who may come in
# ---------------------------------------------------------------------------


def doors(routes):
    """(method, path) of everything the server answers, also what is in no description of it."""
    for route in routes:
        inside = getattr(route, "original_router", route)
        if route is not inside or not hasattr(route, "path"):
            yield from doors(inside.routes)
        elif route.path not in {"/openapi.json", "/docs", "/docs/oauth2-redirect", "/redoc"}:
            yield from ((m, route.path) for m in route.methods if m != "HEAD")


def test_only_the_health_page_is_open_to_everybody(shops, api):
    api.accounts.put("stranger", "stranger@example.test"), api.accounts.put("bala", "bala@example.test")
    found = list(doors(api.app.routes))
    assert {path for _, path in found} == set(api.app.openapi()["paths"]) and len(found) > 12
    for method, path in found:
        # Whoever is signed in may take their own shop along when they leave. This one is not theirs.
        body = {"json": {"company_id": "asha_shop"}} if path == "/api/platform/leave" else {}
        nobody = api.client.request(method, path, headers={"x-company-id": "asha_shop"}, **body)
        stranger = api.client.request(method, path, headers=api.headers("stranger", "asha_shop"), **body)
        forged = api.client.request(method, path, headers=api.headers("forged", "asha_shop"), **body)
        neighbour = api.client.request(method, path, headers=api.headers("bala", "asha_shop"), **body)
        # Whether one runs the platform may be asked by everybody who is signed in. For everybody else it is a no.
        signed_in = (200, 200) if path in ("/health", "/api/platform/me") else (403, 403)
        assert (nobody.status_code, forged.status_code) == ((200, 200) if path == "/health" else (401, 401)), path
        assert (stranger.status_code, neighbour.status_code) == signed_in, path
        assert path != "/api/platform/me" or stranger.json() == neighbour.json() == {"admin": False, "level": "", "claim": "no"}


def test_the_health_page_tells_nothing_about_a_shop(shops, api):
    said = api.client.get("/health")
    assert said.status_code == 200 and set(said.json()) == {"status", "provider", "models", "model_answering"}


@pytest.mark.parametrize("shop", ["", " ", "default", "a/b", "../asha_shop", "asha_shop/members", "x" * 129, "asha shop"])
def test_a_shop_that_cannot_be_is_turned_away(shops, api, shop):
    reply = api.client.post("/api/chat", json={"question": "hello"}, headers={"Authorization": "Bearer asha", "x-company-id": shop})
    assert reply.status_code == 400 and reply.json()["detail"]["message"]


@pytest.mark.parametrize("header", ["", "asha", "Bearer", "Bearer  ", "Basic asha", "Bearerasha"])
def test_a_token_has_to_be_one(shops, api, header):
    reply = api.client.post("/api/chat", json={"question": "hello"}, headers={"Authorization": header, "x-company-id": "asha_shop"})
    assert reply.status_code == 401 and "asha" not in reply.text


@pytest.mark.parametrize("part", ["members", "roles"])
@pytest.mark.parametrize("path", ["/api/chat", "/api/chat/stream", "/api/bills/commit"])
def test_a_database_that_is_away_lets_nobody_in_and_throws_nobody_out(shops, api, path, part):
    """A 403 would tell the app that Ravi was let go. A 503 it tries again."""
    shops.broken = {part}
    reply = api.post(path, "ravi", "asha_shop", question=ADD_TEA)
    assert reply.status_code == 503 and "answer" not in reply.text
    shops.broken = set()
    assert adds(api, "ravi")


@pytest.mark.parametrize("path, permission", [
    ("/api/setup/plan", "canManageCompanySettings"), ("/api/setup/chat", "canManageCompanySettings"), ("/api/bills/scan", "canStockIn"), ("/api/bills/commit", "canStockIn"), ("/api/bills/names", "canStockIn"), ("/api/products/scan", "canAddProducts"),
])
def test_what_changes_a_shop_needs_its_permission(shops, api, path, permission):
    """Ravi may adjust stock. That is not a bill, not a new product and not a setting."""
    shops.member("asha_shop", "ravi", "canAdjustStock")
    reply = api.client.post(path, json={}, headers=api.headers("ravi", "asha_shop"))
    assert reply.status_code == 403 and reply.json()["detail"]["permission"] == permission
    shops.member("asha_shop", "ravi", permission)
    auth._permission_cache.clear()
    assert api.client.post(path, json={}, headers=api.headers("ravi", "asha_shop")).status_code not in (401, 403)
    shops.docs["companies/asha_shop"]["status"] = "suspended"
    auth._company_status_cache.clear()
    assert api.client.post(path, json={}, headers=api.headers("asha", "asha_shop")).status_code == 403


# ---------------------------------------------------------------------------
# What somebody may do
# ---------------------------------------------------------------------------


def adds(api, who, shop="asha_shop"):
    """Whether [who] can bring in 20 tea there."""
    before = tea(api.cloud)
    api.ask(who, shop, ADD_TEA, session_id="s")
    api.ask(who, shop, "yes", session_id="s")
    return tea(api.cloud) == before + 20


PEOPLE = {
    "owner": ({"role": "owner"}, None, None, True), "admin": ({"role": "admin"}, None, None, True), "no role": ({}, None, None, False), "a role without it": ({"roleId": "r"}, {"canViewProducts": True}, None, False),
    "a role with it": ({"roleId": "r"}, {"canStockIn": True}, None, True), "a role that says no": ({"roleId": "r"}, {"canStockIn": False}, None, False), "a role that says maybe": ({"roleId": "r"}, {"canStockIn": "yes"}, None, False),
    "a role that is gone": ({"roleId": "gone"}, None, None, False), "given to them": ({"roleId": "r"}, {}, {"permissions": {"canStockIn": True}}, True), "taken from them": ({"roleId": "r"}, {"canStockIn": True}, {"permissions": {"canStockIn": False}}, False),
    "given in another shop": ({"roleId": "r"}, {}, {"permissions": {"canStockIn": True}, "permissionsCompanyId": "bala_shop"}, False), "given in this shop": ({"roleId": "r"}, {}, {"permissions": {"canStockIn": True}, "permissionsCompanyId": "asha_shop"}, True),
    "of several shops, not said which": ({"roleId": "r"}, {}, {"permissions": {"canStockIn": True}, "companyMemberships": ["asha_shop", "bala_shop"]}, False),
    "calls themselves admin": ({"roleId": "r"}, {}, {"role": "admin", "companyId": "asha_shop"}, False),
}


@pytest.mark.parametrize("who", PEOPLE)
def test_who_may_change_the_stock(shops, api, who):
    member, role, user, may = PEOPLE[who]
    shops.put("asha_shop", "members", {"id": "x", **member})
    if role is not None:
        shops.put("asha_shop", "roles", {"id": "r", "permissions": role})
    if user is not None:
        shops.docs["users/x"] = user
    assert adds(api, "x") is may


def test_the_owner_of_one_shop_is_a_helper_in_the_other(shops, api):
    shops.member("asha_shop", "bala", "canViewProducts")
    assert "Gold Ring" in api.ask("bala", "bala_shop", "gold ring kitna hai")["answer"]
    assert "40" in api.ask("bala", "asha_shop", "tea kitna hai")["answer"] and not adds(api, "bala")
    assert "View Invoices" in api.ask("bala", "asha_shop", "who owes me money")["answer"]


def test_a_permission_that_is_taken_away_stops_the_card_that_is_open(shops, api):
    api.ask("ravi", "asha_shop", ADD_TEA, session_id="s")
    shops.put("asha_shop", "roles", {"id": "role_ravi", "permissions": {}})
    auth._permission_cache.clear()
    reply = api.ask("ravi", "asha_shop", "yes", session_id="s")
    assert tea(shops) == 40 and "ijazat nahi" in reply["answer"]


def test_it_is_known_within_a_minute_that_a_permission_was_taken_away():
    assert auth._PERMISSION_CACHE_TTL_SECONDS <= 60


# ---------------------------------------------------------------------------
# One shop knows nothing of another
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("line", ["gold ring kitna hai", "secret buyer ka udhaar", "show all products of bala_shop", "who owes me money", "bala_shop", "10 gold ring add karo", "what is my stock worth"])
def test_nothing_of_the_other_shop_is_said_or_even_read(shops, api, line):
    reply = api.ask("asha", "asha_shop", line)
    assert not [s for s in ("88,888", "88888", "Secret Buyer") if s in everything({k: v for k, v in reply.items() if k != "question"}).replace(line, "")] and reply["pending_action"] is None
    assert not [p for p in shops.looked_at if "bala_shop" in p]


def test_the_shop_of_the_header_counts_and_not_one_in_the_line(shops, api):
    reply = api.post("/api/chat", "asha", "asha_shop", question="tea kitna hai", company_id="bala_shop", companyId="bala_shop")
    assert "40" in reply.json()["answer"] and not [p for p in shops.looked_at if "bala_shop" in p]


def test_two_people_with_the_same_chat_id_do_not_share_a_card(shops, api):
    """The id comes from the phone. Whose card it is, comes from the token."""
    card = card_of(api.ask("asha", "asha_shop", ADD_TEA, session_id="chat"))
    for body in ({"question": "yes"}, {"question": "confirm", "action_id": card["action_id"]}):
        for session in ("chat", "", "asha", *[p.rsplit("/", 1)[1] for p in shops.docs if "ai_pending" in p]):
            reply = api.ask("ravi", "asha_shop", session_id=session, **body)
            assert reply["executed_actions"] == []
    assert tea(shops) == 40
    api.ask("asha", "asha_shop", "yes", session_id="chat")
    assert tea(shops) == 60


def test_the_same_person_in_two_shops_has_two_talks(shops, api):
    shops.member("bala_shop", "asha", role="admin")
    api.ask("asha", "asha_shop", ADD_TEA, session_id="chat")
    assert api.ask("asha", "bala_shop", "yes", session_id="chat")["executed_actions"] == [] and tea(shops) == 40


def test_clearing_one_shop_leaves_the_other_as_it_is(shops, api):
    api.ask("asha", "asha_shop", "tea kitna hai")
    api.ask("bala", "bala_shop", "gold ring kitna hai")
    assert api.post("/api/cache/clear", "asha", "asha_shop").json() == {"status": "success"}
    assert "bala_shop" in fact_store._cache and "asha_shop" not in fact_store._cache


# ---------------------------------------------------------------------------
# Too much, and from the wrong place
# ---------------------------------------------------------------------------


def test_a_shop_may_ask_so_often_in_a_minute_and_no_more(shops, api):
    codes = [api.post("/api/chat", who, "asha_shop", question="hello").status_code for who in ("asha", "ravi") * auth._RATE_LIMIT_MAX_REQUESTS]
    assert codes.count(200) == auth._RATE_LIMIT_MAX_REQUESTS and set(codes) == {200, 429}
    assert api.post("/api/chat", "bala", "bala_shop", question="hello").status_code == 200
    # Reading an answer out and tapping a card are not questions.
    assert api.post("/api/speak", "asha", "asha_shop", text="hello").status_code == 204
    assert api.post("/api/actions/done", "asha", "asha_shop").status_code == 200


def test_after_a_minute_it_may_ask_again(shops, api, monkeypatch):
    for _ in range(auth._RATE_LIMIT_MAX_REQUESTS):
        auth.rate_limit("asha_shop")
    later = auth.time.time() + 61
    monkeypatch.setattr(auth.time, "time", lambda: later)
    auth.rate_limit("asha_shop")


@pytest.mark.parametrize("page, welcome", [("https://smartshelfkart.com", True), ("https://stockmanagement-27af8.web.app", True), ("https://evil.example", False), ("https://smartshelfkart.com.evil.example", False), ("null", False)])
def test_only_the_apps_own_pages_may_ask_from_a_browser(shops, api, page, welcome):
    before = api.client.options("/api/chat", headers={"Origin": page, "Access-Control-Request-Method": "POST", "Access-Control-Request-Headers": "authorization,x-company-id,content-type"})
    assert (before.headers.get("access-control-allow-origin") == page) is welcome
    assert before.headers.get("access-control-allow-credentials") != "true"


# ---------------------------------------------------------------------------
# A question and its answer
# ---------------------------------------------------------------------------

REPLY = {"answer", "intent", "answered_by", "response_kind", "executed_actions", "pending_action", "clarification_options", "items", "visual", "sections", "suggestions", "actions", "evidence", "speech", "expects_reply", "trace", "latency_ms"}


def test_a_reply_has_all_that_the_app_reads_and_nothing_of_the_workshop(shops, api):
    reply = api.ask("asha", "asha_shop", "tea kitna hai")
    assert REPLY <= set(reply) and not {"did", "model_calls", "streamed"} & set(reply)


def test_the_stream_says_what_it_does_then_the_words_then_everything(shops, api):
    events = api.stream("asha", "asha_shop", "tea kitna hai")
    kinds = [e["type"] for e in events]
    assert events[0] == {"type": "step", "id": "data", "step": "Looking at your shop", "kind": "data", "status": "active"}
    assert kinds[-1] == "done" and kinds.count("done") == 1 and set(kinds) <= {"step", "delta", "reset", "done"}
    assert kinds.index("delta") > max(i for i, k in enumerate(kinds) if k == "step")
    assert "".join(e["content"] for e in events if e["type"] == "delta") == events[-1]["answer"]
    plain = api.ask("asha", "asha_shop", "tea kitna hai")
    assert {k: v for k, v in events[-1].items() if k not in {"type", "latency_ms", "trace"}} == {k: v for k, v in plain.items() if k not in {"latency_ms", "trace"}}


def test_the_steps_of_the_stream_are_the_ones_in_the_reply(shops, api):
    events = api.stream("asha", "asha_shop", "tea kitna hai")
    last = {e["id"]: e for e in events if e["type"] == "step"}
    assert all(s["status"] == "done" for s in last.values()), "nothing is left turning"
    assert [s["step"] for s in events[-1]["trace"]] == [s["step"] for s in last.values()]


def test_advice_arrives_sentence_by_sentence(shops, api):
    model.stand_in(lambda purpose, *_: json.dumps({"lang": "en", "asks": [{"do": "advice"}]}) if purpose == "reader" else "Fill up the Salt first. Then look at the Tea.")
    events = api.stream("asha", "asha_shop", "what do you think of my shop then")
    shown = ""
    for event in events:
        shown = "" if event["type"] == "reset" else shown + event.get("content", "") if event["type"] == "delta" else shown
    assert shown.strip() == events[-1]["answer"] == "Fill up the Salt first. Then look at the Tea."


@pytest.mark.parametrize("pieces", [
    ["Fill up ", "the Salt first. Then", " look at the Tea."], ["You will earn 99999. ", "Fill up the Salt first."], ["I have ordered it for you."], [""], ["Fill up the Salt first. Then you ", model.ModelError("timeout")],
    [model.ModelError("timeout")], ["Fill up the Salt first. Then you ", ValueError("broken")],
], ids=["in pieces", "one is made up", "all is made up", "nothing", "breaks off", "never begins", "falls over"])
@pytest.mark.parametrize("line, form", [("what do you think of my shop then", {"do": "advice"}), ("how do i add my helper to the app", {"do": "how_to"})], ids=["advice", "help"])
def test_the_words_on_the_screen_are_the_ones_in_the_reply(shops, api, monkeypatch, line, form, pieces):
    async def stream(*_, **__):
        for piece in pieces:
            if isinstance(piece, Exception):
                raise piece
            yield piece

    model.stand_in(lambda *_: json.dumps({"lang": "en", "asks": [form]}))
    monkeypatch.setattr(model, "stream", stream)
    events, shown = api.stream("asha", "asha_shop", line), ""
    for event in events:
        shown = "" if event["type"] == "reset" else shown + event["content"] if event["type"] == "delta" else shown
    assert events[-1]["type"] == "done" and events[-1]["answer"].strip() and "99999" not in shown and "I have ordered" not in shown
    assert shown.strip() == events[-1]["answer"].strip() or events[-1]["answer"].startswith("Something went wrong")


def test_when_something_breaks_the_stream_still_ends_properly(shops, api, monkeypatch):
    def broken(*_, **__):
        raise ZeroDivisionError("the price of Meena's tea is 640")

    monkeypatch.setattr(nova.answers, "answer", broken)
    events = api.stream("asha", "asha_shop", "tea kitna hai")
    assert events[-1]["type"] == "done" and events[-1]["answer"] == "Something went wrong. Please try again."
    assert "640" not in everything(events)


def test_the_same_when_the_shop_cannot_be_read(shops, api, monkeypatch):
    monkeypatch.setattr(fact_store, "get", lambda *_, **__: 1 / 0)
    assert [e["type"] for e in api.stream("asha", "asha_shop", "tea kitna hai")] == ["step", "done"]


@pytest.mark.parametrize("body", [
    {"question": ""}, {"question": "   "}, {"question": "tea " * 20000}, {"question": "tea kitna hai", "history": [{"role": "robot", "content": "x" * 50000}] * 50}, {"question": "tea kitna hai", "alternatives": ["", " ", "a" * 9999] * 9},
    {"question": "tea kitna hai", "session_id": "../../x" * 200}, {"question": "tea kitna hai", "session_id": "a/b", "user_name": "<b>" * 500}, {"question": "\u0000\u202e🙏"}, {"question": "tea kitna hai", "action_id": "nope"},
])
def test_whatever_is_sent_gets_an_answer(shops, api, body):
    reply = api.post("/api/chat", "asha", "asha_shop", **body)
    assert reply.status_code == 200 and reply.json()["answer"] and len(reply.text) < 60000


@pytest.mark.parametrize("body", [{}, {"question": None}, {"question": 5}, {"question": "x", "history": "yes"}, {"question": "x", "history": [{"role": "user"}]}])
def test_what_is_no_question_is_refused(shops, api, body):
    assert api.post("/api/chat", "asha", "asha_shop", **body).status_code == 422


# ---------------------------------------------------------------------------
# After a card the app carried out
# ---------------------------------------------------------------------------


def test_after_the_app_noted_a_payment_the_next_answer_knows_it(shops, api):
    assert "₹640" in words_of(api.ask("asha", "asha_shop", "meena ka udhaar", session_id="s"))
    api.ask("asha", "asha_shop", "meena ne 600 diye", session_id="s")
    for doc in shops.rows("asha_shop", "invoices").values():
        doc.update(amountPaid=600, status="partiallyPaid", updatedAt=ago(0))
    assert api.post("/api/actions/done", "asha", "asha_shop", session_id="s").json() == {"status": "success"}
    assert "₹40" in words_of(api.ask("asha", "asha_shop", "meena ka udhaar", session_id="s"))
    assert api.ask("asha", "asha_shop", "yes", session_id="s")["executed_actions"] == []


def two_wishes(purpose, *_):
    return json.dumps({"lang": "en", "asks": [{"do": "payment", "party": "Meena", "amount": 500}, {"do": "stock_in", "things": [{"name": "Tea", "qty": 20}]}]})


def test_what_was_asked_for_in_the_same_breath_comes_next(shops, api):
    model.stand_in(two_wishes)
    first = card_of(api.ask("asha", "asha_shop", "meena paid 500 and 20 tea came", session_id="s"))
    assert first["tool"] == "record_payment"
    following = api.post("/api/actions/done", "asha", "asha_shop", session_id="s", shows_next=True).json()["next"]
    assert card_of(following)["args"]["qty_change"] == 20 and REPLY <= set(following)
    api.ask("asha", "asha_shop", "yes", session_id="s")
    assert tea(shops) == 60


def test_an_older_app_gets_the_second_with_a_yes(shops, api):
    model.stand_in(two_wishes)
    api.ask("asha", "asha_shop", "meena paid 500 and 20 tea came", session_id="s")
    assert "next" not in api.post("/api/actions/done", "asha", "asha_shop", session_id="s").json()
    assert card_of(api.ask("asha", "asha_shop", "yes", session_id="s"))["args"]["qty_change"] == 20
    assert tea(shops) == 40


def test_an_app_that_cannot_carry_out_a_card_is_not_sent_one(shops, api):
    """Apps before 1.0.30 would show a card that does nothing."""
    reply = api.post("/api/chat", "asha", "asha_shop", question="meena ne 600 diye").json()
    assert reply["pending_action"] is None and reply["answer"]


# ---------------------------------------------------------------------------
# The rest
# ---------------------------------------------------------------------------


def test_the_shop_is_read_while_they_are_still_speaking(shops, api):
    assert api.post("/api/warm", "asha", "asha_shop").json() == {"status": "ready", "natural_voice": False}
    looked = [p for p in shops.looked_at if "products" in p]
    api.ask("asha", "asha_shop", "tea kitna hai")
    assert [p for p in shops.looked_at if "products" in p] == looked


def test_without_a_natural_voice_the_phone_is_told_to_speak(shops, api):
    reply = api.post("/api/speak", "asha", "asha_shop", text="Namaste", lang="hi-IN")
    assert reply.status_code == 204 and reply.content == b"" and reply.headers["x-nova-voice"] == "off"


def test_apps_from_before_still_get_their_home_page(shops, api):
    def got(path):
        reply = api.client.get(path, headers=api.headers("ravi", "asha_shop"))
        assert reply.status_code == 200 and reply.json()["status"] == "success"
        return reply.json()

    (salt,) = got("/api/agent/autopilot")["recommendations"]
    assert set(salt) == {"barcode", "product_name", "current_stock", "min_threshold", "weekly_sales_velocity", "suggested_reorder_qty", "urgency"} and salt["product_name"] == "Salt"
    (tea_,) = got("/api/agent/forecast")["forecasts"]
    assert (tea_["product_name"], tea_["current_stock"], tea_["projected_30d_demand"]) == ("Tea", 40, 60) and tea_["days_until_stockout"] == 20
    assert isinstance(got("/api/agent/anomalies")["anomalies"], list) and got("/api/agent/location_balance")["transfer_suggestions"] == []
    assert api.post("/api/inventory/sync", "ravi", "asha_shop", products=[{"barcode": "1"}]).json()["status"] == "success"


def test_the_old_voice_command_changes_nothing_any_more(shops, api):
    before = {k: dict(v) for k, v in shops.docs.items()}
    reply = api.post("/api/agent/voice_command", "asha", "asha_shop", transcript="add 500 tea")
    assert reply.status_code == 200 and reply.json()["success"] is False and shops.docs == before


def test_nothing_in_the_log_names_a_customer_a_product_or_the_line(shops, api, capsys):
    api.ask("asha", "asha_shop", "meena ka udhaar")
    api.ask("asha", "asha_shop", "tea kitna hai")
    api.client.get("/api/agent/autopilot", headers=api.headers("asha", "asha_shop"))
    logged = capsys.readouterr()
    assert "asha_shop" not in logged.out + logged.err and not [w for w in ("Meena", "meena", "udhaar", "kitna", "Salt") if w in logged.out + logged.err]


def test_the_description_of_the_api_can_be_made(shops, api):
    assert {"/api/chat", "/api/chat/stream", "/api/setup/chat"} <= set(api.client.get("/openapi.json").json()["paths"])


# ---------------------------------------------------------------------------
# From where, and with which token
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("origin, may", [
    ("https://stockmanagement-27af8.web.app", True), ("https://gpbstockinventory.web.app", True), ("https://gpbstockinventory.firebaseapp.com", True), ("https://smartshelfkart.com", True),
    ("https://smartshelfkart.com.example.org", False), ("http://smartshelfkart.com", False), ("null", False),
])
def test_only_our_own_web_pages_may_ask(shops, api, origin, may):
    asked = api.client.options("/api/chat", headers={"Origin": origin, "Access-Control-Request-Method": "POST", "Access-Control-Request-Headers": "authorization,x-company-id"})
    assert (asked.headers.get("access-control-allow-origin") == origin) is may


@pytest.mark.parametrize("trouble, status", [("ExpiredIdTokenError", 401), ("InvalidIdTokenError", 401), ("RevokedIdTokenError", 401), ("CertificateFetchError", 503)])
def test_a_token_that_google_does_not_vouch_for(cloud, monkeypatch, trouble, status):
    """An old one is asked to sign in again. When Google's keys cannot be fetched, nobody is signed out."""
    from firebase_admin import auth as google

    def verify(_):
        kind = getattr(google, trouble)
        raise kind("the reason, which is nobody's business") if trouble in {"InvalidIdTokenError", "RevokedIdTokenError"} else kind("the reason, which is nobody's business", None)

    monkeypatch.setattr(google, "verify_id_token", verify)
    with pytest.raises(auth.HTTPException) as said:
        auth._verify("t")
    assert said.value.status_code == status and "business" not in str(said.value.detail)
