"""A place that got another name, or was closed, while the goods still say the old one.

The app writes them anew behind a rename, forty at a time, and reads them by the new name until
then (``test/services/place_move_test.dart``). Nova has to know the same places.
"""

import pytest
from conftest import SHOP, Talk, ago, bill, open_shop, product, saved, sold, words_of
from facts import fact_store

import place_names
import writes

NEW_NAME = {"settings": {"locations": ["Main Store", "Back room"], "oldPlaceNames": {"Godown": "Back room"}}}
CLOSED = {"settings": {"locations": ["Main Store"], "oldPlaceNames": {"Shop 2": "Main Store"}, "closedPlaces": {"Shop 2": {"id": "x", "to": "Main Store"}}}}


def test_the_names_are_those_of_the_app():
    names = place_names.PlaceNames(NEW_NAME["settings"])
    assert (names.of("Godown"), names.of("Main Store"), names.of("Attic")) == ("Back room", "Main Store", "Attic")
    assert names.said("Main Store → Godown") == "Main Store → Back room"
    assert names.counts({"Godown": 40, "Back room": 2, "Main Store": None}) == {"Back room": 42, "Main Store": 0}
    assert names.before == {"Godown": "Back room"}
    closed = place_names.PlaceNames(CLOSED["settings"])
    # Goods are where they went. The past happened where it happened.
    assert (closed.of("Shop 2"), closed.said("Shop 2 → Main Store")) == ("Main Store", "Shop 2 → Main Store")
    # In a row, round in a circle, and a place that is there again.
    assert place_names.PlaceNames({"locations": ["C"], "oldPlaceNames": {"A": "B", "B": "C"}}).of("A") == "C"
    assert place_names.PlaceNames({"locations": [], "oldPlaceNames": {"A": "B", "B": "A"}}).of("A") in {"A", "B"}
    assert place_names.PlaceNames({"locations": ["A", "B"], "oldPlaceNames": {"A": "B"}}).of("A") == "A"
    for nothing in (None, {}, {"oldPlaceNames": None, "locations": None, "closedPlaces": []}, "x"):
        assert place_names.PlaceNames(nothing).of("A") == "A" and not place_names.PlaceNames(nothing)


def test_nova_knows_one_place_and_not_two():
    facts = open_shop(
        [product("Rice", 45, location_quantities={"Godown": 40, "Main Store": 5}), product("Salt", 7, location_quantities={"Back room": 7})],
        company=NEW_NAME, invoices=[bill({**sold("rice", 2, 10), "location": "Godown"})],
        transactions=[{"id": "t", "productId": "rice", "productName": "Rice", "type": "stock_out", "quantity": 2, "date": ago(1), "location": "Godown"}],
    )
    assert facts.known_locations == ["Back room", "Main Store"]
    assert facts.products[0].location_quantities == {"Back room": 40, "Main Store": 5}
    assert {line.place for i in facts.invoices for line in i.lines} == {"Back room"}


@pytest.mark.parametrize("said", ["Back room", "back room", "godown", "Godown"])
def test_who_goes_on_saying_the_old_name_is_understood(said):
    open_shop([product("Rice", 45, location_quantities={"Godown": 40, "Main Store": 5})], company=NEW_NAME)
    words = words_of(Talk()(f"rice kitna hai {said} mein", maybe={"do": "look", "about": "stock", "things": [{"name": "Rice"}], "place": said}))
    assert "40" in words and "45" not in words, words


def test_stock_goes_to_the_new_name_and_nothing_is_lost(cloud):
    cloud.open(SHOP, saved("Rice", 45, location_quantities={"Godown": 40, "Main Store": 5}, heldQuantity=3, heldLocationQuantities={"Godown": 3}), company=NEW_NAME)
    rice = fact_store.get(SHOP, force=True).products[0]
    done = writes.update_stock(rice, -10, reason="Sold", company_id=SHOP, location="Back room")
    assert done["success"], done
    now = cloud.rows(SHOP, "products")["rice"]
    assert (now["quantity"], now["locationQuantities"]) == (35, {"Back room": 30, "Main Store": 5})
    # 27 of the 30 are free.
    assert not writes.update_stock(rice, -28, reason="Sold", company_id=SHOP, location="Back room")["success"]
    # A card from before the new name was said.
    assert writes.update_stock(rice, 5, reason="Came in", company_id=SHOP, location="Godown")["success"]
    assert cloud.rows(SHOP, "products")["rice"]["locationQuantities"] == {"Back room": 35, "Main Store": 5}
    assert {t["location"] for t in cloud.rows(SHOP, "transactions").values()} == {"Back room"}
    assert writes.transfer_stock(fact_store.get(SHOP, force=True).products[0], "Back room", "Main Store", 5, SHOP)["success"]
    assert cloud.rows(SHOP, "products")["rice"]["locationQuantities"] == {"Back room": 30, "Main Store": 10}


def test_a_closed_place(cloud):
    cloud.open(SHOP, saved("Rice", 12, location_quantities={"Shop 2": 5, "Main Store": 7}), company=CLOSED)
    rice = fact_store.get(SHOP, force=True).products[0]
    assert rice.location_quantities == {"Main Store": 12}
    assert writes.audit_inventory(rice, 10, company_id=SHOP, location="Main Store")["success"]
    assert cloud.rows(SHOP, "products")["rice"]["locationQuantities"] == {"Main Store": 10}
