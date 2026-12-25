"""Small categories stand on a big one: "Cream" and "Salty" on "Biscuits".

A product has the small one. Whoever asks for the big one means all of it, and a sum by
category adds up under the big one, as in the app (``test/utils/category_tree_test.dart``).
"""

import sums
from conftest import SHOP, Talk, bill, open_shop, product, sold, words_of
from facts import big_categories, fact_store

CATEGORIES = [
    {"id": "b", "name": "Biscuits"},
    {"id": "c", "name": "Cream", "parentId": "b"},
    {"id": "s", "name": "Soap"},
]
GOODS = [
    product("Oreo", 10, price=10, category="Cream", categoryId="c"),
    product("Marie", 5, price=20, category="Biscuits", categoryId="b"),
    product("Lux", 4, price=30, category="Soap", categoryId="s"),
]


def test_a_sum_by_category_adds_up_under_the_big_one():
    facts = open_shop(GOODS, categories=CATEGORIES, invoices=[bill(sold("oreo", 2, 10), sold("marie", 1, 20), sold("lux", 1, 30))])
    groups = sums.by_group(facts, "category")
    assert {name: len(rows) for name, rows in groups.items()} == {"Biscuits": 2, "Soap": 1}
    by = sums.sales(fact_store.get(SHOP), sums.days_for("last_days", 30), sums.Only(), "category")
    assert {row.name: row.paid for row in by.rows} == {"Biscuits": 40, "Soap": 30}


def test_who_asks_for_the_big_one_means_its_small_ones_too():
    facts = open_shop(GOODS, categories=CATEGORIES)
    oreo = next(p for p in facts.products if p.name == "Oreo")
    assert oreo.is_in({"Biscuits"}) and oreo.is_in(["Cream"]) and not oreo.is_in({"Soap"})
    said = words_of(Talk()("biscuits mein kitna maal hai", maybe={"do": "look", "about": "worth", "category": "Biscuits"}))
    assert "200" in said, said
    said = words_of(Talk()("cream ka maal kitne ka hai", maybe={"do": "look", "about": "worth", "category": "Cream"}))
    assert "100" in said and "200" not in said, said


def test_the_levels_are_those_of_the_app():
    assert big_categories(CATEGORIES) == {"c": "Biscuits"}
    # The big one was deleted by an app that knows nothing of small ones.
    assert big_categories([{"id": "c", "name": "Cream", "parentId": "gone"}]) == {}
    three = [{"id": "f", "name": "Food"}, {"id": "b", "name": "Biscuits", "parentId": "f"}, {"id": "c", "name": "Cream", "parentId": "b"}]
    assert big_categories(three) == {"b": "Food", "c": "Food"}
    assert big_categories([{"id": "a", "name": "A", "parentId": "a"}]) == {}
