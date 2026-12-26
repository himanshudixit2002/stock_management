"""When the connection to the database is lost in the middle.

Its answer can get lost after it has written. "Nothing was changed" is then wrong, and the
same thing done again is done twice. And half a bill is worse than none: nobody can tell
which half.
"""

import json
from datetime import datetime, timedelta, timezone

import bills
import pytest
from conftest import moved, saved
from facts import fact_store

import model

SHOP = "asha_shop"


@pytest.fixture
def shop(api, cloud):
    cloud.open(
        SHOP, saved("Tea", 40, 100, 60), saved("Salt", 30, 20, 15), saved("Biscuits", 12, 10, 8, baseUnit="box"), saved("Old Import", 20, 50, 30, locationQuantities={}),
        transactions=[moved("tea", 2, days=d) for d in range(1, 30)], company={"settings": {"locations": ["Shop"]}},
    )
    cloud.member(SHOP, "asha", role="owner")
    return cloud


def left(cloud, name):
    return cloud.rows(SHOP, "products")[name]["quantity"]


def row(pid, qty, rate=10, **more):
    return {"status": "matched", "product_id": pid, "qty": qty, "buy_rate": rate, **more}


def new(name, qty, rate=10):
    return {"status": "new", "create_new": True, "name": name, "qty": qty, "buy_rate": rate}


def add(api, *lines, key="bill-key-0001", **body):
    return api.post("/api/bills/commit", "asha", SHOP, supplier_name="Metro", bill_number="B-1", idempotency_key=key, lines=list(lines), **body)


def message(reply):
    return reply.json()["detail"]["message"]


BILL = (row("tea", 10, 62), row("salt", 5, 16), new("Soap", 24, 30))


# ---------------------------------------------------------------------------
# A bill
# ---------------------------------------------------------------------------


def untouched(cloud):
    return (left(cloud, "tea"), left(cloud, "salt"), len(cloud.rows(SHOP, "products")), len(cloud.rows(SHOP, "transactions"))) == (40, 30, 4, 29)


def added(cloud):
    names = {p["name"]: p["quantity"] for p in cloud.rows(SHOP, "products").values()}
    return (names["Tea"], names["Salt"], names["Soap"], len(cloud.rows(SHOP, "transactions"))) == (50, 35, 24, 32)


def test_a_bill_is_one_step(shop, api):
    reply = add(api, *BILL)
    assert reply.status_code == 200 and reply.json()["added"] == 3 and added(shop)
    assert shop.commits == 2                     # "I am at it", and the bill


def test_it_got_lost_before_it_was_written(shop, api):
    shop.goes_wrong = {2: "before"}
    reply = add(api, *BILL)
    assert reply.status_code == 503 and message(reply) == "Nothing was added. Please try again." and untouched(shop)
    # And trying again works at once.
    assert add(api, *BILL).status_code == 200 and added(shop)


def test_it_was_written_and_the_answer_got_lost(shop, api):
    shop.goes_wrong = {2: "after"}
    reply = add(api, *BILL)
    assert reply.status_code == 200 and reply.json()["added"] == 3 and added(shop)
    assert add(api, *BILL).json() == reply.json() and added(shop)


def test_when_nobody_can_tell_it_says_so(shop, api, monkeypatch):
    shop.goes_wrong = {2: "after"}
    real = bills._after_an_error

    def and_then_it_is_away(*a):
        shop.broken = {"bill_commits"}
        return real(*a)

    monkeypatch.setattr(bills, "_after_an_error", and_then_it_is_away)
    reply = add(api, *BILL)
    assert reply.status_code == 503 and "can't tell" in message(reply) and "Nothing" not in message(reply)
    # It had been written. The same bill once more is told so, and does not go in twice.
    shop.broken = set()
    assert add(api, *BILL).json()["added"] == 3 and added(shop)


def test_a_bill_that_was_left_in_the_middle_can_be_added_later(shop, api):
    """The machine went away while it was at it."""
    shop.put(SHOP, "bill_commits", {"id": "bill-key-0001", "status": "in_progress", "created_at": datetime.now(timezone.utc)})
    assert add(api, *BILL).status_code == 409 and untouched(shop)
    shop.docs[f"companies/{SHOP}/bill_commits/bill-key-0001"]["created_at"] = datetime.now(timezone.utc) - timedelta(seconds=bills._ADDING_SECONDS + 1)
    assert add(api, *BILL).status_code == 200 and added(shop)


def test_one_row_that_cannot_go_in_keeps_the_others_out(shop, api):
    shop.docs[f"companies/{SHOP}/products/salt"]["locationQuantities"] = {"Shop": 3}       # and the total is 30
    reply = add(api, *BILL)
    assert reply.status_code == 400 and "Salt" in message(reply) and untouched(shop)
    shop.docs[f"companies/{SHOP}/products/salt"]["locationQuantities"] = {"Shop": 30}
    fact_store.bump(SHOP)
    assert add(api, *BILL).status_code == 200 and added(shop)


def test_a_plan_with_room_for_one_takes_neither_of_two(shop, api):
    shop.docs[f"companies/{SHOP}"]["plan"] = {"planId": "starter", "limitOverrides": {"products": 5}}
    reply = add(api, row("tea", 10), new("Soap", 24), new("Shampoo", 6))
    assert reply.status_code == 400 and "can have 5" in message(reply) and untouched(shop)
    assert add(api, row("tea", 10), new("Soap", 24), key="bill-key-0002").status_code == 200 and left(shop, "tea") == 50


def test_two_rows_of_one_product_add_up(shop, api):
    assert add(api, row("tea", 10, 62), row("tea", 5, 60)).status_code == 200
    tea = shop.rows(SHOP, "products")["tea"]
    assert (tea["quantity"], sum(tea["locationQuantities"].values()), tea["costPrice"]) == (55, 55, 60)


def test_what_is_counted_in_something_else_by_now_is_scanned_again(shop, api):
    """Two boxes were read and checked. Meanwhile the shop counts biscuits in packets."""
    shop.docs[f"companies/{SHOP}/products/biscuits"].update(baseUnit="pcs", unit="pcs", quantity=120, locationQuantities={"Shop": 120})
    fact_store.bump(SHOP)
    reply = add(api, row("biscuits", 2, 80, unit="box"))
    assert reply.status_code == 400 and "scan the bill again" in message(reply) and left(shop, "biscuits") == 120


def test_stock_without_a_place_is_added_to_and_not_lost(shop, api):
    assert add(api, row("old_import", 5, location="Shop")).status_code == 200
    old = shop.rows(SHOP, "products")["old_import"]
    assert old["quantity"] == 25 and sum(old["locationQuantities"].values()) in (0, 25)


# ---------------------------------------------------------------------------
# A yes to Nova
# ---------------------------------------------------------------------------


def yes_to(api, line, goes_wrong, broken=()):
    """What she says after the yes, when the change itself goes wrong."""
    card = api.ask("asha", SHOP, line, session_id="s")["pending_action"]
    assert card is not None
    cloud = api.cloud
    # The yes itself is taken in a transaction of its own.
    cloud.goes_wrong = {cloud.commits + 1 + n: how for n, how in goes_wrong.items()}
    cloud.broken = set(broken)
    reply = api.ask("asha", SHOP, "yes", session_id="s")
    cloud.broken = set()
    return reply["answer"]


def test_it_is_done_although_the_answer_got_lost(shop, api):
    said = yes_to(api, "add 20 tea", {1: "after"})
    assert left(shop, "tea") == 60 and "60" in said and "not" not in said.lower()


def test_it_is_not_done_and_she_says_so(shop, api):
    said = yes_to(api, "add 20 tea", {1: "before"})
    assert left(shop, "tea") == 40 and "Nothing was changed" in said


def test_she_does_not_say_that_nothing_was_changed_when_she_cannot_know(shop, api):
    said = yes_to(api, "add 20 tea", {1: "after"}, broken={"transactions"})
    assert left(shop, "tea") == 60 and "can't tell" in said and "Nothing was changed" not in said


def test_of_several_it_is_said_which_is_done_which_is_unsure_and_which_is_not(shop, api, monkeypatch):
    things = [{"name": "Tea", "qty": 20}, {"name": "Salt", "qty": 5}, {"name": "Biscuits", "qty": 2}]
    model.stand_in(lambda purpose, *_: json.dumps({"lang": "en", "asks": [{"do": "stock_in", "things": things}]}))
    monkeypatch.setattr(bills.writes, "came_through", lambda ref: None)
    said = yes_to(api, "all of these came in: 20 tea and 5 salt and 2 biscuits", {2: "before"})
    assert (left(shop, "tea"), left(shop, "salt"), left(shop, "biscuits")) == (60, 30, 12)
    first, second = said.split("\n\n", 1)
    assert "Tea" in first and "Salt" in second and "Biscuits" in second and "Biscuits" not in first
