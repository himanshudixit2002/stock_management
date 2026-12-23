"""A stock change on a product kept in two places asks where, without a model."""

import testkit  # sets OFFLINE_MODE

import asyncio

import pytest
from facts import fact_store
from graph import rag_pipeline
from knowledge_graph import graph_for
from pending import pending_actions
from planner import plan

CID = "location_question_test"


def _product(pid, name, shelves):
    return {
        "id": pid, "barcode": pid.upper(), "name": name, "stock": sum(shelves.values()),
        "min_threshold": 5, "category": "Beverages", "cost_price": 48, "selling_price": 70,
        "location": next(iter(shelves)), "location_quantities": shelves,
    }


@pytest.fixture(autouse=True)
def shop():
    pending_actions.clear(CID, "s")
    return testkit.seed(
        [
            _product("mango1", "Mango Drink 1L", {"Main Store": 4, "Warehouse": 9}),
            _product("chai1", "Masala Chai 250g", {"Main Store": 40}),
        ],
        company_id=CID,
    )


def say(text, permissions=("*",)):
    return asyncio.run(
        rag_pipeline.ainvoke(
            {
                "question": text, "company_id": CID, "session_id": "s", "history": [],
                "facts": fact_store.get(CID, force=True), "permissions": set(permissions),
                "business_type": "retail_store",
            }
        )
    )


def test_asks_then_previews_then_writes():
    asked = say("add 5 units of Mango Drink")
    assert asked["response_kind"] == "clarification" and asked["llm_calls"] == 0
    assert asked["clarification_options"] == [
        {"name": "Main Store", "stock": 4}, {"name": "Warehouse", "stock": 9},
    ]
    assert not asked.get("pending_action"), "nothing to confirm until the shelf is known"

    preview = say("Warehouse")
    assert preview["response_kind"] == "preview"
    assert preview["pending_action"]["args"]["location"] == "Warehouse"
    assert preview["pending_action"]["args"]["qty_change"] == 5

    say("confirm")
    assert fact_store.get(CID, force=True).by_barcode("MANGO1").quantity == 18


def test_naming_the_shelf_up_front_skips_the_question():
    preview = say("remove 2 units of Mango Drink in Main Store")
    assert preview["response_kind"] == "preview"
    assert preview["pending_action"]["args"]["location"] == "Main Store"
    assert preview["pending_action"]["args"]["qty_change"] == -2


def test_an_order_is_not_held_up_by_where_stock_sits():
    preview = say("order 20 units of Mango Drink")
    assert preview["response_kind"] == "preview"
    assert preview["pending_action"]["tool"] == "create_purchase_order"


def test_moving_on_drops_the_question():
    say("add 5 units of Mango Drink")
    assert "40" in say("how many Masala Chai do i have")["generation"]
    assert not say("Warehouse").get("pending_action")


def test_cancel_and_yes():
    say("add 5 units of Mango Drink")
    assert say("yes")["response_kind"] == "clarification", "yes does not name a shelf"
    assert "nothing was changed" in say("cancel")["generation"].lower()
    assert fact_store.get(CID, force=True).by_barcode("MANGO1").quantity == 13


def test_permission_is_checked_before_asking():
    refused = say("add 5 units of Mango Drink", permissions=("canViewProducts",))
    assert "not allowed" in refused["generation"]
    assert not refused.get("clarification_options")


def test_shelves_with_everyday_names_are_recognised(shop):
    graph = graph_for(shop)
    want = {"location": ["Main Store"]}
    assert plan("how much stock is in Main Store", graph).queries[0].scopes == want
    history = [{"role": "user", "content": "how much stock is in Warehouse"}]
    assert plan("what about Main Store?", graph, history).queries[0].scopes == want
