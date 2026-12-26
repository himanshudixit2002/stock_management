"""What a yes does to the database.

The rules of the app's own screens hold for Nova as well, because no security rule looks at
what she writes: nothing kept aside is given away, a total is the sum of its places, a full
plan is full, and a move of stock is written down so that the app can read it.
"""

import random

import pytest
from conftest import SHOP, Talk, ago, card_of, options_of, saved, words_of
from facts import fact_store
from pending import pending_actions

import memory
import plan_limits
import writes

EGGS = "Eggs Tray"


@pytest.fixture
def shop(cloud):
    """One product in one place, one in two, one of which some is kept aside, and one from an old import that has no place."""
    cloud.open(
        SHOP, saved(EGGS, 40, 90, 70), saved("Rice", 100, location_quantities={"Shop": 30, "Godown": 70}), saved("Soap", 20, heldQuantity=15, heldLocationQuantities={"Shop": 15}, vendor_id="v1", vendor_name="Mehta"),
        company={"settings": {"locations": ["Shop", "Godown"]}}, vendors=[{"id": "v1", "name": "Mehta", "leadTimeDays": 4}],
    )
    return cloud


def on_shelf(cloud, pid):
    return cloud.rows(SHOP, "products")[pid]


def written(cloud):
    """The moves of stock in the shop's history."""
    return list(cloud.rows(SHOP, "transactions").values())


def meanwhile(cloud, pid, **changes):
    """Somebody changes the product on another phone. Nova has not heard of it."""
    cloud.docs[f"companies/{SHOP}/products/{pid}"].update(changes)


# ---------------------------------------------------------------------------
# Stock
# ---------------------------------------------------------------------------


def test_what_came_in_is_on_the_shelf_and_in_the_history(shop):
    talk = Talk()
    talk("20 eggs tray aa gaye")
    assert on_shelf(shop, "eggs_tray")["quantity"] == 40 and written(shop) == []
    talk("haan")
    now = on_shelf(shop, "eggs_tray")
    assert (now["quantity"], now["locationQuantities"], now["updatedByName"]) == (60, {"Shop": 60}, "Ask AI")
    (move,) = written(shop)
    assert {k: move[k] for k in ("productId", "productName", "type", "quantity", "userName")} == {"productId": "eggs_tray", "productName": EGGS, "type": "stock_in", "quantity": 20, "userName": "Ask AI"}


def test_the_next_answer_already_knows(shop):
    talk = Talk()
    talk("20 eggs tray aa gaye")
    talk("haan")
    assert "60" in words_of(talk("eggs tray kitna hai"))


def test_what_goes_out_keeps_what_it_cost_that_day(shop):
    """The price paid changes later. The profit of this sale must not."""
    talk = Talk()
    talk("5 eggs tray nikalo")
    meanwhile(shop, "eggs_tray", costPrice=72.5)
    talk("haan")
    assert written(shop)[0]["unitCostAtSale"] == 72.5
    # Unknown is left out. As 0 it would be all profit.
    shop.docs[f"companies/{SHOP}/products/eggs_tray"].pop("costPrice")
    talk("3 eggs tray nikalo")
    talk("haan")
    assert [("unitCostAtSale" in m) for m in written(shop) if m["quantity"] == 3] == [False]


def test_a_yes_changes_the_number_there_is_and_not_the_one_on_the_card(shop):
    """Thirty were sold at the counter while the card was open."""
    talk = Talk()
    talk("20 eggs tray aa gaye")
    meanwhile(shop, "eggs_tray", quantity=10, locationQuantities={"Shop": 10})
    said = talk("haan")
    assert on_shelf(shop, "eggs_tray")["quantity"] == 30 and "30" in words_of(said)


REFUSALS = [
    ("20 eggs tray nikalo", {"quantity": 10, "locationQuantities": {"Shop": 10}}, "10"), ("20 eggs tray nikalo", {"heldQuantity": 35, "heldLocationQuantities": {"Shop": 35}}, "5"),
    ("20 eggs tray nikalo", {"quantity": 50}, "add up"), ("20 eggs tray aa gaye", {"quantity": 50}, "add up"), ("20 eggs tray aa gaye", {"baseUnit": "dozen"}, "dozen"),
]


@pytest.mark.parametrize("line, changes, why", REFUSALS, ids=["sold meanwhile", "kept aside meanwhile", "totals that disagree", "adding to them as well", "counted in another unit now"])
def test_when_it_cannot_be_done_any_more_nothing_is(shop, line, changes, why):
    talk = Talk()
    talk(line)
    meanwhile(shop, "eggs_tray", **changes)
    before = dict(on_shelf(shop, "eggs_tray"))
    reply = talk("haan")
    assert on_shelf(shop, "eggs_tray") == before and written(shop) == []
    assert reply["executed_actions"][0]["result"]["success"] is False and why in reply["answer"]


def test_a_product_deleted_meanwhile_does_not_come_back(shop):
    for line in ("20 eggs tray aa gaye", "5 eggs tray nikalo"):
        shop.put(SHOP, "products", saved(EGGS, 40))
        fact_store.bump(SHOP)
        talk = Talk()
        talk(line)
        shop.docs.pop(f"companies/{SHOP}/products/eggs_tray")
        talk("haan")
        assert "eggs_tray" not in shop.rows(SHOP, "products") and written(shop) == []


# Was wrong once. writes.set_min_threshold sets with merge=True: a product that was deleted meanwhile comes back as a document with nothing but a limit
def test_nor_does_it_when_only_its_limit_is_set(shop):
    talk = Talk()
    talk("eggs tray 15 bache to batana", read={"do": "limit", "things": [{"name": EGGS, "qty": 15}], "amount": 15})
    shop.docs.pop(f"companies/{SHOP}/products/eggs_tray")
    talk("haan")
    assert "eggs_tray" not in shop.rows(SHOP, "products")


def test_what_is_kept_aside_is_not_given_away(shop):
    """Twenty soaps, fifteen of them promised."""
    talk = Talk()
    talk("6 soap nikalo")
    talk("haan")
    assert on_shelf(shop, "soap")["quantity"] == 20
    talk = Talk()
    talk("5 soap nikalo")
    talk("haan")
    assert on_shelf(shop, "soap")["quantity"] == 15


def test_from_two_places_it_is_taken_where_it_was_said(shop):
    talk = Talk()
    assert set(options_of(talk("10 rice nikalo"))) == {"Godown", "Shop"}
    talk("shop")
    talk("haan")
    assert on_shelf(shop, "rice")["locationQuantities"] == {"Shop": 20, "Godown": 70} and on_shelf(shop, "rice")["quantity"] == 90
    assert written(shop)[0]["location"] == "Shop"


# Was wrong once. writes.update_stock looks for 'damage' in the reason whichever way it goes: a delivery is written as type 'damage', and history and reports count it as thrown away
def test_goods_that_came_for_damaged_ones_are_goods_that_came(shop):
    talk = Talk()
    talk("5 eggs tray damage ke badle mein aaye", read={"do": "stock_in", "things": [{"name": EGGS, "qty": 5}], "words": "damage ke badle"})
    talk("haan")
    assert on_shelf(shop, "eggs_tray")["quantity"] == 45 and written(shop)[0]["type"] == "stock_in"


def test_several_products_on_one_card_are_each_written(shop):
    talk = Talk()
    talk("20 eggs tray aur 3 soap aaye", read={"do": "stock_in", "things": [{"name": EGGS, "qty": 20}, {"name": "Soap", "qty": 3}]})
    meanwhile(shop, "soap", quantity=99)                       # and one of them cannot be done
    reply = talk("haan")
    assert on_shelf(shop, "eggs_tray")["quantity"] == 60 and on_shelf(shop, "soap")["quantity"] == 99
    result = reply["executed_actions"][0]["result"]
    assert (result["applied"], result["failed"]) == (1, 1) and "Soap" in reply["answer"].split("\n\n")[1]


# ---------------------------------------------------------------------------
# Counted, moved
# ---------------------------------------------------------------------------


def count(talk, n, name=EGGS, **more):
    talk(f"{name} gine to {n} nikle bhai", read={"do": "count", "things": [{"name": name, "qty": n}], **more})
    return talk("haan")


def test_a_count_is_the_number_from_now_on(shop):
    count(Talk(), 37)
    assert on_shelf(shop, "eggs_tray")["quantity"] == 37 and written(shop)[0]["type"] == "adjustment" and written(shop)[0]["quantity"] == 3


# Was wrong once. writes._transaction_payload writes no quantityDelta for an adjustment. StockTransactionModel needs it: without it history cannot tell 3 more from 3 less, and neither can demand.days_of
@pytest.mark.parametrize("n, change", [(37, -3), (46, 6)])
def test_a_count_says_which_way_it_went(shop, n, change):
    count(Talk(), n)
    assert written(shop)[0]["quantityDelta"] == change


# Was wrong once. writes.audit_inventory gives no actual_stock back when the count was right, and changes.run asks for it: KeyError, 'something went wrong'
def test_a_count_that_was_right_is_fine(shop):
    talk = Talk()
    talk("eggs tray gine to 41 nikle bhai", read={"do": "count", "things": [{"name": EGGS, "qty": 41}]})
    meanwhile(shop, "eggs_tray", quantity=41, locationQuantities={"Shop": 41})
    reply = talk("haan")
    assert "41" in reply["answer"] and written(shop) == []


def test_one_place_counted_leaves_the_other_alone(shop):
    count(Talk(), 25, "Rice", place="Shop")
    assert on_shelf(shop, "rice")["locationQuantities"] == {"Shop": 25, "Godown": 70} and on_shelf(shop, "rice")["quantity"] == 95


def test_moving_changes_the_places_and_not_the_total(shop):
    talk = Talk()
    talk("20 rice godown se shop mein rakho", read={"do": "move", "things": [{"name": "Rice", "qty": 20}], "place": "Godown", "to_place": "Shop"})
    talk("haan")
    now = on_shelf(shop, "rice")
    assert now["locationQuantities"] == {"Shop": 50, "Godown": 50} and now["quantity"] == 100
    assert (written(shop)[0]["type"], written(shop)[0]["quantity"]) == ("transfer", 20)


def test_what_is_kept_aside_in_a_place_stays_there(shop):
    talk = Talk()
    talk("60 rice godown se shop mein rakho", read={"do": "move", "things": [{"name": "Rice", "qty": 60}], "place": "Godown", "to_place": "Shop"})
    meanwhile(shop, "rice", heldQuantity=20, heldLocationQuantities={"Godown": 20})
    talk("haan")
    assert on_shelf(shop, "rice")["locationQuantities"] == {"Shop": 30, "Godown": 70}


# ---------------------------------------------------------------------------
# A product from an old import, with no place written down
# ---------------------------------------------------------------------------


@pytest.fixture
def old_import(cloud):
    cloud.open(SHOP, {**saved("Old Lamp", 10), "locationQuantities": {}}, saved(EGGS, 40), company={"settings": {"locations": ["Shop"]}})
    return cloud


# Was wrong once. changes._place takes the only place of the shop though the product is not in it: writes then says 'internal check failed' or 'only 0 units are free at Shop'
@pytest.mark.parametrize("line, form, left", [
    ("5 old lamp aa gaye", {"do": "stock_in", "things": [{"name": "Old Lamp", "qty": 5}]}, 15), ("5 old lamp nikalo", {"do": "stock_out", "things": [{"name": "Old Lamp", "qty": 5}]}, 5),
    ("old lamp gine to 12 nikle", {"do": "count", "things": [{"name": "Old Lamp", "qty": 12}]}, 12),
], ids=["add", "take out", "count"])
def test_stock_without_a_place_can_be_changed(old_import, line, form, left):
    talk = Talk()
    talk(line, maybe=form)
    talk("haan")
    now = on_shelf(old_import, "old_lamp")
    assert now["quantity"] == left and sum(now["locationQuantities"].values()) in (0, left)


TWO = {"Main": 75, "Shelf": 85}
PLANS = [
    # Hide & Seek, 160 in two places. A hundred went, one place was cut off at nothing, and fifteen were lost.
    (TWO, {}, -100, None, {"Main": 60, "Shelf": 0}), (TWO, {}, 40, None, {"Main": 75, "Shelf": 125}), (TWO, {}, -50, "Main", {"Main": 25, "Shelf": 85}), (TWO, {}, 10, "Shelf", {"Main": 75, "Shelf": 95}),
    (TWO, {"Shelf": 25}, -135, None, {"Main": 0, "Shelf": 25}), (TWO, {"Shelf": 25}, -150, None, None), ({"Shelf": 100}, {"Shelf": 35}, -65, "Shelf", {"Shelf": 35}), ({"Shelf": 100}, {"Shelf": 35}, -66, "Shelf", None),
    ({}, {}, -20, None, {}), ({"Main": 10}, {}, 5, "Cold", {"Main": 10, "Cold": 5}), ({"Main": 10}, {}, -5, "Cold", None),
]


@pytest.mark.parametrize("places, held, change, where, after", PLANS)
def test_from_which_place_it_goes_when_nobody_said(places, held, change, where, after):
    """The fullest first, never what is kept aside, and nothing out of a place that has it not."""
    found, problem = writes._plan_location_changes(places, held, change, where)
    assert found == after and bool(problem) is (after is None)


def test_whatever_happens_the_total_is_the_sum_of_its_places():
    """Three hundred changes by chance. What cannot be done is refused and not bent."""
    luck = random.Random(7)
    done = 0
    for _ in range(300):
        places = {f"L{i}": luck.randint(0, 200) for i in range(luck.randint(1, 4))}
        held = {k: luck.randint(0, v) for k, v in places.items() if v and luck.random() < 0.5}
        change = luck.randint(-250, 250)
        after, problem = writes._plan_location_changes(places, held, change, luck.choice([None, *places]))
        if problem is None:
            done += 1
            assert sum(after.values()) == sum(places.values()) + change and all(v >= (held.get(k, 0) if change < 0 else 0) for k, v in after.items())
    assert done > 100


# ---------------------------------------------------------------------------
# Orders, new products, and what the plan allows
# ---------------------------------------------------------------------------


def test_an_order_is_a_draft_for_the_right_supplier(shop):
    talk = Talk()
    talk("30 soap mangwa do")
    talk("haan")
    ((name, order),) = shop.rows(SHOP, "purchaseOrders").items()
    assert name.startswith("PO-") and (order["status"], order["vendorId"], order["vendorName"], order["totalAmount"]) == ("draft", "v1", "Mehta", 180)
    assert order["items"] == [{"productId": "soap", "productName": "Soap", "quantity": 30, "receivedQuantity": 0, "unitPrice": 6.0, "receivedLocation": ""}]
    assert 3 <= (order["expectedDate"] - ago(0)).days <= 4, "Mehta needs four days"
    assert shop.docs[f"companies/{SHOP}"]["counts"]["purchaseOrders"] == 1 and on_shelf(shop, "soap")["quantity"] == 20


def test_orders_count_on(shop):
    # Two from before the numbers: they keep their letters, and are counted.
    shop.put(SHOP, "purchaseOrders", {"id": "o1", "status": "received"}, {"id": "o2", "status": "received"})
    talk = Talk()
    talk("30 soap mangwa do")
    talk("haan")
    assert [o["number"] for o in shop.rows(SHOP, "purchaseOrders").values() if "number" in o] == [3]
    shop.put(SHOP, "purchaseOrders", {"id": "o3", "status": "received", "number": 11})
    talk = Talk()
    talk("20 soap mangwa do")
    talk("haan")
    assert sorted(o["number"] for o in shop.rows(SHOP, "purchaseOrders").values() if "number" in o) == [3, 11, 12]


def test_two_suppliers_are_two_orders(shop):
    shop.put(SHOP, "products", saved("Tea", 5, vendor_id="v2", vendor_name="Shah"))
    talk = Talk()
    talk("30 soap aur 10 tea mangwa do", read={"do": "order", "things": [{"name": "Soap", "qty": 30}, {"name": "Tea", "qty": 10}]})
    reply = talk("haan")
    assert sorted(o["vendorName"] for o in shop.rows(SHOP, "purchaseOrders").values()) == ["Mehta", "Shah"] and "2" in words_of(reply)
    assert sorted(o["number"] for o in shop.rows(SHOP, "purchaseOrders").values()) == [1, 2]


def add_biscuit(talk, **more):
    talk("naya product parle biscuit jodo 10 rupaye 24 piece shop mein", read={"do": "new_product", "name": "Parle Biscuit", "amount": 10, "things": [{"name": "Parle Biscuit", "qty": 24}], "place": "Shop", **more})
    return talk("haan")


def test_a_new_product_has_all_that_the_app_reads(shop):
    add_biscuit(Talk())
    ((pid, made),) = [(k, v) for k, v in shop.rows(SHOP, "products").items() if v["name"] == "Parle Biscuit"]
    assert (made["quantity"], made["sellingPrice"], made["locationQuantities"], made["heldQuantity"], made["unitsPerPack"], made["baseUnit"]) == (24, 10, {"Shop": 24}, 0, 1, "pcs")
    assert {"barcode", "categoryId", "categoryName", "costPrice", "company", "size", "description", "lowStockThreshold", "vendorPrices", "createdAt", "updatedAt", "createdByName", "heldLocationQuantities"} <= set(made)
    (opening,) = written(shop)
    assert (opening["productId"], opening["type"], opening["quantity"]) == (pid, "stock_in", 24)


def test_a_new_product_is_counted_as_the_settings_say(shop):
    shop.docs[f"companies/{SHOP}"]["settings"]["unitConversions"] = [{"id": "r", "packUnit": "box", "unitsPerPack": 12, "baseUnit": "pcs"}]
    add_biscuit(Talk())
    made = next(p for p in shop.rows(SHOP, "products").values() if p["name"] == "Parle Biscuit")
    assert (made["packUnit"], made["unitsPerPack"], made["baseUnit"], made["quantity"]) == ("box", 12, "pcs", 24)


def test_a_full_plan_is_full_for_nova_too(shop):
    """She writes past the security rules, so she has to look herself."""
    shop.docs[f"companies/{SHOP}"]["plan"] = {"planId": "starter", "limitOverrides": {"products": 3, "purchaseOrders": 0}}
    reply = add_biscuit(Talk())
    assert "Your shop can have 3 products, and no more." in reply["answer"], "no word of a plan while everything is free"
    shop.docs["publicConfig/platform"] = {"freeForAll": False}
    reply = add_biscuit(Talk())
    assert "Your Starter plan has room for 3 products." in reply["answer"] and len(shop.rows(SHOP, "products")) == 3 and written(shop) == []
    shop.docs[f"companies/{SHOP}"]["plan"]["limitOverrides"]["products"] = 4
    add_biscuit(Talk())
    assert len(shop.rows(SHOP, "products")) == 4 and shop.docs[f"companies/{SHOP}"]["counts"]["products"] == 4


def test_what_is_switched_off_nova_does_not_do_either(shop):
    came, went, spent = ("20 eggs tray aa gaye", {}), ("sold 5 eggs tray", {}), ("spent 200 on tea", {"read": {"do": "expense", "amount": 200, "words": "tea"}})
    assert all(Talk()(line, **how)["pending_action"] for line, how in (came, went, spent))
    shop.docs["publicConfig/platform"] = {"features": {"stockIn": False, "expenses": False, "suppliers": False}}
    fact_store.bump(SHOP)
    new = ("add supplier Metro Wholesale", {"read": {"do": "new_supplier", "name": "Metro Wholesale"}})
    for line, how in (came, spent, new):
        reply = Talk()(line, **how)
        assert reply["pending_action"] is None and ("switched off" in reply["answer"] or "band hai" in reply["answer"]), reply["answer"]
    assert Talk()(went[0])["pending_action"], "only what was switched off"
    shop.docs[f"companies/{SHOP}"]["plan"] = {"featureOverrides": {"stockIn": True}}
    fact_store.bump(SHOP)
    assert Talk()(came[0])["pending_action"], "this shop alone still has it"


def test_when_nobody_can_count_nothing_is_made(shop, monkeypatch):
    """A full plan must not open because the database is slow."""
    def away(*_):
        raise plan_limits.PlanLimitUnavailableError(plan_limits.PRODUCTS)

    monkeypatch.setattr(plan_limits, "collection_count", away)
    reply = add_biscuit(Talk())
    assert len(shop.rows(SHOP, "products")) == 3 and "Try again in a minute" in reply["answer"]


def test_a_full_plan_takes_no_more_orders(shop):
    shop.docs["publicConfig/platform"] = {"freeForAll": False}
    shop.docs[f"companies/{SHOP}"]["plan"] = {"planId": "starter"}
    shop.put(SHOP, "purchaseOrders", *[{"id": f"o{n}", "status": "received"} for n in range(100)])
    talk = Talk()
    talk("30 soap mangwa do")
    assert "has room for 100 lists to suppliers" in talk("haan")["answer"] and len(shop.rows(SHOP, "purchaseOrders")) == 100


@pytest.mark.parametrize("company, there, allowed", [
    ({}, 9000, True), ({"plan": {"planId": "max"}}, 9000, True), ({"plan": {"planId": "a plan nobody knows"}}, 9000, True), ({"plan": {"planId": "starter"}}, 249, True), ({"plan": {"planId": "starter"}}, 250, False),
    ({"plan": {"planId": "starter"}, "counts": {"products": 1}}, 250, False), ({"plan": {"planId": "starter"}, "counts": {"products": 250}}, 3, False),
    ({"plan": {"planId": "starter", "limitOverrides": {"products": 400}}}, 250, True), ({"plan": {"planId": "starter", "limitOverrides": {"products": -1}}}, 9000, True), ({"plan": {"planId": "growth"}}, 1999, True), ({"plan": {"planId": "growth"}}, 2000, False),
], ids=["no plan written", "max", "unknown plan", "one left", "full", "a counter that says too little", "a counter that says more", "raised by hand", "no limit by hand", "growth", "growth, full"])
def test_how_many_products_a_plan_allows(cloud, monkeypatch, company, there, allowed):
    cloud.docs["publicConfig/platform"] = {"freeForAll": False}
    cloud.open(SHOP, company=company)
    monkeypatch.setattr(plan_limits, "collection_count", lambda *_: there)
    counter, why_not = plan_limits.room_for(cloud, SHOP, company, plan_limits.PRODUCTS)
    assert (counter is not None) is allowed and bool(why_not) is not allowed


def test_a_plan_changed_by_the_platform_counts_at_once(cloud):
    cloud.docs["publicConfig/platform"] = {"freeForAll": False}
    cloud.open(SHOP, *[saved(f"P{n}") for n in range(2)], company={"plan": {"planId": "starter"}})
    cloud.docs["plans/starter"] = {"label": "Starter Plus", "limits": {"products": 2}}
    counter, why_not = plan_limits.room_for(cloud, SHOP, {"plan": {"planId": "starter"}}, plan_limits.PRODUCTS)
    assert counter is None and "Your Starter Plus plan has room for 2 products" in why_not


# ---------------------------------------------------------------------------
# A workspace that is closed
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("line, form", [
    ("20 eggs tray aa gaye", {"do": "stock_in", "things": [{"name": EGGS, "qty": 20}]}), ("30 soap mangwa do", {"do": "order", "things": [{"name": "Soap", "qty": 30}]}),
    ("eggs tray gine to 30 nikle", {"do": "count", "things": [{"name": EGGS, "qty": 30}]}), ("eggs tray 15 bache to batana", {"do": "limit", "things": [{"name": EGGS}], "amount": 15}),
    ("5 rice godown se shop mein", {"do": "move", "things": [{"name": "Rice", "qty": 5}], "place": "Godown", "to_place": "Shop"}),
    ("naya product tea 10 rupaye 5 piece shop mein", {"do": "new_product", "name": "Tea", "amount": 10, "things": [{"name": "Tea", "qty": 5}], "place": "Shop"}),
], ids=["stock", "order", "count", "limit", "move", "new product"])
def test_nothing_is_changed_in_a_workspace_that_was_suspended(shop, line, form):
    talk = Talk()
    talk(line, maybe=form)
    shop.docs[f"companies/{SHOP}"]["status"] = "suspended"
    before = {k: v for k, v in shop.docs.items() if "ai_" not in k}
    reply = talk("haan")
    assert {k: v for k, v in shop.docs.items() if "ai_" not in k} == before and "not active" in reply["answer"]


# ---------------------------------------------------------------------------
# More than one machine
# ---------------------------------------------------------------------------


def another_machine():
    """The next request lands on a server that was not there before."""
    pending_actions._store.clear()
    pending_actions._done.clear()
    memory.forget()
    fact_store._cache.clear()


def test_the_yes_may_reach_another_machine_than_the_card(shop):
    talk = Talk()
    talk("20 eggs tray aa gaye")
    another_machine()
    talk("haan")
    assert on_shelf(shop, "eggs_tray")["quantity"] == 60


def test_a_yes_that_was_sent_again_is_answered_and_not_done_again(shop):
    """The connection broke before the answer came. The phone sends the same tap once more."""
    talk = Talk()
    action = card_of(talk("20 eggs tray aa gaye"))["action_id"]
    first = talk("confirm", action_id=action)
    for _ in range(2):
        another_machine()
        again = talk("confirm", action_id=action)
        assert on_shelf(shop, "eggs_tray")["quantity"] == 60 and len(written(shop)) == 1
        assert words_of(again) == words_of(first)


def test_the_same_card_tapped_on_two_machines_is_done_once(shop):
    talk = Talk()
    action = card_of(talk("20 eggs tray aa gaye"))["action_id"]
    there = dict(pending_actions._store)
    talk("confirm", action_id=action)
    another_machine()
    pending_actions._store.update(there)                        # the other one still has its own copy of the card
    talk("confirm", action_id=action)
    assert on_shelf(shop, "eggs_tray")["quantity"] == 60


def test_what_was_talked_about_is_known_on_the_other_machine_too(shop):
    talk = Talk()
    talk("eggs tray kitna hai")
    another_machine()
    talk("aur iska rate kya hai bhai", read={"do": "look", "about": "price", "things": [{"name": EGGS}]})
    assert EGGS in talk.asked[-1][1].split("LAST:")[1].split("\n")[0]


def test_a_database_that_is_away_changes_nothing_and_says_so(shop):
    talk = Talk()
    talk("20 eggs tray aa gaye")
    shop.broken = {"ai_pending"}
    reply = talk("haan")
    assert reply["answer"] and reply["executed_actions"] == []
    shop.broken = set()
    assert on_shelf(shop, "eggs_tray")["quantity"] == 40
