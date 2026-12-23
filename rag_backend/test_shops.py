"""A product is found by its name in any kind of shop, and only when it is named.

The shops are in ``evals/shops.py``: books, gifts, medicines, clothes, hardware
and mobiles, with the shapes that broke a live bookshop.
"""

import testkit  # noqa: F401  (sets OFFLINE_MODE)

import asyncio

import embedder
import hearing
import naming
import planner
import pytest
from evals import meaning, recorded, shops


@pytest.fixture(autouse=True)
def meanings_by_google():
    embedder.set_embedder(recorded.Recorded())
    yield
    embedder.set_embedder(None)


@pytest.mark.parametrize("shop, least", [
    ("books", 0.95), ("gifts", 0.99), ("medicines", 0.99), ("clothes", 0.99), ("hardware", 0.99), ("mobiles", 0.99),
])
def test_products_are_found_by_name(shop, least):
    facts = shops.seed(shop)
    asked = asyncio.run(shops.names(facts, f"shop-{shop}", list(dict.fromkeys(shops.goods(shop)))))
    missed = [row for row in asked if row[1] in {"lost", "wrong"}]
    assert 1 - len(missed) / len(asked) >= least, missed


def test_a_question_about_the_shop_is_not_about_a_book():
    facts = shops.seed("books")
    asked = asyncio.run(shops.questions(facts, "shop-books", [*meaning.STRANGERS, *meaning.LOCKED]))
    missed = [row for row in asked if not row[1]]
    assert 1 - len(missed) / len(asked) >= 0.9, missed


@pytest.fixture(scope="module")
def books():
    return shops.seed("books")


@pytest.mark.parametrize("said", [
    "how rich is my stock", "which stock is stuck", "what is going down in my stock", "whose money is pending with me",
    "which people have to give me money", "how can i earn more from this shop", "help me decide what to get for the store",
    "what if i sell more", "which stock is not going to last long",
])
def test_everyday_words_name_nothing(books, said):
    assert not hearing.listen(said, books).names


@pytest.mark.parametrize("said, name", [
    ("how many the power do i have", "The Power"),
    ("price of the best of me", "The Best of Me"),
    ("how many what if do i have", "What If"),
    ("add 5 one of us is lying", "One of Us Is Lying"),
    ("where is the girl", "The Girl with the Dragon Tattoo"),
    ("where is demon slayer vol. 3", "Demon Slayer Vol. 3"),
    ("where the crawads sing kitna hai", "Where the Crawdads Sing"),
    ("price of Demon Slayer Vol. 1 (Movie Tie-in Edition) - Copy 1", "Demon Slayer Vol. 1 (Movie Tie-in Edition) - Copy 1"),
])
def test_names_made_of_everyday_words_are_still_names(books, said, name):
    found = hearing.listen(said, books).names
    assert [[p.name for p in n.products] for n in found] == [[name]]


def test_a_title_with_and_in_it_is_one_question(books):
    from knowledge_graph import graph_for

    plan = planner.plan("how many the splendid and the vile do i have", graph_for(books))
    assert len(plan.queries) == 1
    assert plan.question == "how many the splendid and the vile do i have"
    assert "zq" not in plan.queries[0].text


def test_the_marker_for_a_name_is_never_seen(books):
    for i, said in enumerate(("price of the best of me", "thinking fast and slow kitna hai", "how many atomic habits do i have")):
        state = asyncio.run(shops.ask(books, "shop-books", said, f"marker{i}"))
        shown = str([state.get(k) for k in ("generation", "suggestions", "clarification_options", "speech", "trace_steps", "visual")])
        assert "zq" not in shown.lower(), shown


def test_two_of_the_same_keep_their_whole_name():
    gifts = shops.seed("gifts")
    found = hearing.listen("how many elegant board game do i have", gifts).names[0]
    assert found.word == "elegant board game" and {p.name for p in found.products} == {"Elegant Board Game"}


@pytest.mark.parametrize("name, spoken", [
    ("Can't Hurt Me (Movie Tie-in Edition) - Copy 1", "Can't Hurt Me"),
    ("The Hard Thing About Hard Things", "The Hard Thing About Hard Things"),
    ("One of Us Is Lying", "One of Us Is Lying"),
    ("Demon Slayer Vol. 2", "Demon Slayer Vol. 2"),
    ("Can't Hurt Me: Master Your Mind (Paperback) - Copy 1", "Can't Hurt Me"),
    ("The Subtle Art of Not Caring: Vol. 14", "The Subtle Art of Not Caring: Vol. 14"),
    ("Maggi 2-Minute Noodles 70g", "Maggi 2-Minute Noodles 70g"),
    ("Coconut Hair Oil 200 ml", "Coconut Hair Oil 200 ml"),
    ("Surf Excel (1 kg)", "Surf Excel (1 kg)"),
    ("Dolo 650 Tablet", "Dolo 650 Tablet"),
])
def test_names_are_shortened_as_people_would(name, spoken):
    assert naming.spoken_name(name) == spoken


def test_goods_stay_goods():
    # A shop can sell these, so one word of them is a name.
    for word in ("milk", "butter", "tea", "chai", "watch", "book", "soap"):
        assert not naming.is_everyday(word)


def test_half_of_a_category_is_enough():
    from knowledge_graph import graph_for

    rows = [("Tintin", "Manga & Graphic Novels"), ("Red Mug", "Mugs & Drinkware"), ("Steel Bottle", "Mugs & Drinkware"), ("Pen", "Office")]
    facts = testkit.seed([
        {"id": f"h{i}", "barcode": f"77{i}", "name": n, "category": c, "stock": 4 + i, "min_threshold": 1, "cost_price": 1, "selling_price": 2, "location": "A"}
        for i, (n, c) in enumerate(rows)
    ], company_id="halves")
    for said, want in (("manga kitni bachi hai", "Manga & Graphic Novels"), ("which mugs do i have", "Mugs & Drinkware")):
        plan = planner.plan(said, graph_for(facts))
        assert plan.queries[0].scopes.get("category") == [want], said
        state = asyncio.run(shops.ask(facts, "halves", said, said))
        assert "4 products" not in state["generation"], state["generation"]
