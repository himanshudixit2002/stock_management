"""Adding a product by talking to Nova, message by message.

Each talk runs through the whole pipeline, the way the app sends it. The old
version asked "What should the product be called?" for ever when the answer was
only the name, saved "Tata Salt" as "that Salt", and did not know "naya product
add karo"; every one of those is a line below.
"""

import asyncio

import pytest
import testkit

import graph
import new_product
from pending import pending_actions

PLACES = ["Shop Floor", "Store Room"]
_session = [0]


@pytest.fixture
def talk():
    """Sends messages one after another and returns what came back to each."""
    _session[0] += 1
    session = f"new-product-{_session[0]}"

    def send(*messages, places=PLACES, permissions=frozenset({"*"})):
        facts = testkit.seed()
        # The seeded products sit on a shelf of their own.
        for product in facts.products:
            product.location_quantities.clear()
        facts.configured_locations = list(places)
        facts.categories = [{"id": "c1", "name": "Snacks"}, {"id": "c2", "name": "Soap"}]
        replies = []
        for message in messages:
            replies.append(asyncio.run(graph.rag_pipeline.ainvoke({
                "question": message, "company_id": testkit.TEST_COMPANY, "session_id": session,
                "facts": facts, "permissions": permissions,
            })))
        return replies

    yield send
    pending_actions.clear(testkit.TEST_COMPANY, session)


def card(reply):
    action = reply.get("pending_action")
    assert action, reply.get("generation")
    return action["args"]


def test_one_answer_at_a_time(talk):
    replies = talk("add a new product", "Maggi Masala", "20", "15", "shop floor")
    said = [r["generation"] for r in replies]
    assert "name" in said[0]
    assert "price" in said[1] and "how many" in said[1]
    assert "How many" in said[2]
    assert "Shop Floor" in said[3] and "Store Room" in said[3]
    assert card(replies[-1]) == {"name": "Maggi Masala", "selling_price": 20.0, "quantity": 15, "location": "Shop Floor"}


@pytest.mark.parametrize("message, expected", [
    ("add new product Lux Soap price 38 quantity 24 shop floor", ("Lux Soap", 38, 24)),
    ("add product Parle-G, 10 rupees, 2 dozen, shop floor", ("Parle-G", 10, 24)),
    ("Maggi masala naam ka naya item jodo, chaudah rupaye, bees packet, shop floor", ("Maggi Masala", 14, 20)),
    ("create product Dettol soap 35 rupaye ka 12 piece shop floor", ("Dettol Soap", 35, 12)),
    ("add a new product called Tata Salt, 28 rs, 50 packets, in Shop Floor", ("Tata Salt", 28, 50)),
    ("add new product Dolo 650, 30 rs, 15 strips, shop floor", ("Dolo 650", 30, 15)),
    ("add new product Colgate 100 gram, 60 rupees, 8 pieces shop floor", ("Colgate 100 gram", 60, 8)),
    ("naya product jodo Aashirvaad Atta 5 kg, 280 rupaye, 6 packet, shop floor", ("Aashirvaad Atta 5 kg", 280, 6)),
    ("नया सामान जोड़ो पारले जी दस रुपये दो दर्जन शॉप फ्लोर", ("Parle-G", 10, 24)),
])
def test_everything_in_one_message(talk, message, expected):
    args = card(talk(message)[-1])
    assert (args["name"], args["selling_price"], args["quantity"]) == expected
    assert args["location"] == "Shop Floor"


def test_hindi_is_answered_in_hindi(talk):
    replies = talk("naya product add karo", "Good Day biscuit", "das rupaye bees packet", "store room mein")
    assert "naam kya hai" in replies[0]["generation"]
    assert "daam kya hai" in replies[1]["generation"]
    assert "kahan rakha hai" in replies[2]["generation"]
    assert card(replies[-1])["selling_price"] == 10 and card(replies[-1])["location"] == "Store Room"
    assert "Sahi hai?" in replies[-1]["generation"]


def test_the_card_can_be_corrected_before_saving(talk):
    replies = talk("add new product Lux Soap 38 rs 24 pcs shop floor", "price 40", "30 packets", "store room", "naam Lux Rose")
    assert card(replies[1])["selling_price"] == 40
    assert card(replies[2])["quantity"] == 30
    assert card(replies[3])["location"] == "Store Room"
    final = card(replies[4])
    assert (final["name"], final["selling_price"], final["quantity"]) == ("Lux Rose", 40, 30)


def test_yes_saves_it_and_says_so_simply(talk):
    reply = talk("add new product Lux Soap 38 rs 24 pcs shop floor", "yes")[-1]
    assert "Saved!" in reply["generation"] and "24" in reply["generation"]
    assert not reply.get("pending_action")


def test_a_price_can_be_left_out(talk):
    replies = talk("add new product Vim Bar", "skip", "20", "shop floor")
    assert "selling_price" not in card(replies[-1])
    assert "price is empty" in replies[-1]["generation"]


def test_nothing_is_asked_for_ever(talk):
    replies = talk("add new product Vim Bar", "hello", "hmm", "hello", "hmm", "moon", "mars", "sun")
    asked = [r["generation"] for r in replies]
    assert len(set(asked)) >= 5
    assert "Like: 10" in asked[1]
    done = next(r for r in replies if r.get("pending_action"))
    assert card(done)["location"] in PLACES and "I put it at" in done["generation"]


def test_an_unknown_place_is_named_back(talk):
    reply = talk("add new product Vim Bar 10 rs 5 pcs", "Aisle 99")[-1]
    assert "Aisle 99" in reply["generation"] and "Shop Floor" in reply["generation"]


def test_one_place_is_not_worth_a_question(talk):
    args = card(talk("add new product Vim Bar 10 rs 5 pcs", places=["Shop"])[-1])
    assert args["location"] == "Shop"


def test_a_product_that_is_there_is_not_added_twice(talk):
    replies = talk("add new product Fresh Apples 30 rs 12 pcs", "yes")
    assert "already in your list" in replies[0]["generation"]
    assert replies[1]["pending_action"]["tool"] == "update_stock"
    assert replies[1]["pending_action"]["args"]["qty_change"] == 12


def test_unless_it_really_is_another_one(talk):
    replies = talk("add new product Fresh Apples", "no", "Fresh Apples Kashmir 1 kg", "90 rs", "30", "floor")
    assert "different product" in replies[1]["generation"]
    assert card(replies[-1])["name"] == "Fresh Apples Kashmir 1 kg"


def test_a_question_in_the_middle_is_answered(talk):
    reply = talk("add new product Colgate", "how much stock of apples do I have?")[-1]
    assert "Apples" in reply["generation"] and "Colgate" not in reply["generation"]


def test_no_drops_it(talk):
    replies = talk("add new product Colgate", "cancel")
    assert "nothing was saved" in replies[-1]["generation"].lower()


def test_none_left_is_a_count(talk):
    assert card(talk("naya product add karo Vim Bar das rupaye", "khatam", "shop floor")[-1])["quantity"] == 0


def test_without_permission_nothing_starts(talk):
    reply = talk("add new product Colgate", permissions=frozenset())[-1]
    assert not reply.get("pending_action") and "not allowed" in reply["generation"].lower()


@pytest.mark.parametrize("said, wanted", [
    ("add a new product called Sterile Gloves", True), ("create a product", True), ("register new item", True),
    ("add new sku", True), ("naya product add karo", True), ("product add karna hai", True), ("naya saman jodo", True),
    ("नया सामान जोड़ो", True), ("ek naya item daalo", True),
    ("add 10 maggi", False), ("which new products came this week?", False), ("naya stock add karo 20 maggi", False),
    ("show me new items", False), ("how do I add a new product?", False), ("add 5 to all low stock items", False),
])
def test_what_starts_it(said, wanted):
    assert new_product.wants(said) is wanted
