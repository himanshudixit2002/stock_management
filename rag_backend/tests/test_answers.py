"""Answers as they are heard at a counter: the first sentence says it, and unknown is not nothing."""

import json
import os
import re

import asks
import pytest
from conftest import SHOP, Talk, ago, bill, card_of, customers, everything, ist, moved, open_shop, product, sold, stock, words_of
from evals import medical

import local_shop

MILK, BUTTER, CURD, SALT, ATTA, PARLE, LAYS, BOX = "Amul Milk 1L", "Amul Butter 500g", "Mother Dairy Curd 400g", "Tata Salt 1kg", "Aashirvaad Atta 5kg", "Parle-G 800g", "Lays Magic Masala", "Mystery Box"


@pytest.fixture
def shop():
    def p(pid, name, left, limit, category, cost, price, shelves, supplier):
        return product(name, left, price, cost, id=pid, category=category, min_threshold=limit, location_quantities=shelves, vendor_id=supplier.lower().replace(" ", "_"), vendor_name=supplier)

    return open_shop(
        [
            p("milk", MILK, 6, 20, "Dairy", 50, 60, {"Front Shelf": 6}, "Amul Distributors"), p("butter", BUTTER, 0, 10, "Dairy", 230, 275, {"Cold Room": 0}, "Amul Distributors"),
            p("curd", CURD, 45, 15, "Dairy", 30, 35, {"Cold Room": 45}, "Mother Dairy"), p("salt", SALT, 120, 30, "Grocery", 20, 28, {"Godown": 100, "Front Shelf": 20}, "Metro Wholesale"),
            p("atta", ATTA, 8, 12, "Grocery", 210, 245, {"Godown": 8}, "Metro Wholesale"), p("parle", PARLE, 200, 40, "Snacks", 70, 85, {"Front Shelf": 200}, "Metro Wholesale"),
            p("lays", LAYS, 3, 25, "Snacks", 16, 20, {"Front Shelf": 3}, "PepsiCo India"), p("box", BOX, 10, 2, "Snacks", 0, 50, {"Front Shelf": 10}, ""),
        ],
        customers=customers("Sharma Traders", "Patel Stores"), transactions=[moved("milk", 9, days=2), moved("milk", 9, days=9), moved("parle", 4, days=3), moved("salt", 20, days=1, kind="stock_in")],
        batches=[{"id": "b1", "productId": "milk", "productName": MILK, "batchNumber": "M1", "quantity": 4, "expiryDate": ago(-3), "status": "active"},
                 {"id": "b2", "productId": "curd", "productName": CURD, "batchNumber": "C1", "quantity": 20, "expiryDate": ago(-40), "status": "active"},
                 {"id": "b3", "productId": "parle", "productName": PARLE, "batchNumber": "P1", "quantity": 5, "expiryDate": ago(6), "status": "active"},
                 {"id": "b4", "productId": "salt", "productName": SALT, "batchNumber": "S1", "quantity": 5, "expiryDate": ago(-2), "status": "recalled"},
                 {"id": "b5", "productId": "lays", "productName": LAYS, "batchNumber": "L1", "quantity": 0, "expiryDate": ago(-2), "status": "active"}],
        invoices=[bill(sold("salt", 100, 28, 20), to="Sharma Traders", paid=300, due=-18, days=20), bill(sold("curd", 3, 35, 30), to="Patel Stores", days=4)],
        purchase_orders=[{"id": "po1", "status": "sent", "expectedDate": ago(-2), "items": [{"productId": "atta", "quantity": 30, "receivedQuantity": 10}]}],
    )


def asked(about, line="can you look that up for me please", **more):
    """The reply to a form about something, for somebody who speaks English."""
    import phrases

    phrases.forget()
    return Talk()(line, read={"do": "look", "about": about, **more})


def things(*names):
    return [{"name": n} for n in names]


# ---------------------------------------------------------------------------
# The first sentence is the answer
# ---------------------------------------------------------------------------

FIRST = [
    ("what is running low", ["Butter", "finished", "Lays"]), ("low stock dikhao", ["Butter", "khatam", "kam"]), ("what should i order", ["to buy", "First"]), ("what is my stock worth", ["8 products", "₹24,815"]),
    ("best sellers", ["Salt", "100"]), ("how many products do i have", ["8 products"]), ("what is expiring soon", ["Parle-G 800g has expired", "Amul Milk 1L expires in 3 days"]), ("dead stock", ["not sold in 60 days"]),
    ("amul milk 1l kitna hai", ["6", "kam hai"]), ("who owes me money", ["Sharma Traders", "₹2,500"]), ("what will finish first", ["Amul Milk 1L", "days"]), ("which products earn least", ["Aashirvaad Atta 5kg", "14.3%"]),
    ("how is my shop doing", ["1 product is finished", "3 low"]), ("hello", ["Nova"]), ("what can you do", ["Nova"]), ("show all products", ["8 products", "3 categories"]), ("what is on order", ["Aashirvaad Atta 5kg"]),
    ("what stock came in today", ["arrived today"]), ("which product is costliest", ["Amul Butter 500g", "₹275"]), ("क्या खत्म हो गया", ["Butter", "khatam"]),
]


@pytest.mark.parametrize("line, parts", FIRST, ids=[line for line, _ in FIRST])
def test_the_first_sentences_are_the_whole_answer(shop, line, parts):
    reply = Talk()(line)
    heard = words_of(reply)
    assert not [p for p in parts if p not in heard], heard
    assert len(heard.split()) <= 48 and "|" not in heard


@pytest.mark.parametrize("line", [line for line, _ in FIRST])
def test_every_answer_can_be_read_out_and_sent(shop, line):
    reply = Talk()(line)
    assert reply["speech"]["text"] and reply["speech"]["lang"] in {"hi-IN", "en-IN"}
    json.dumps(reply, allow_nan=False)
    assert "****" not in reply["answer"] and "None" not in reply["answer"] and "nan" not in reply["answer"]


@pytest.mark.parametrize("line, kind, visual", [
    ("amul milk 1l kitna hai", "product_detail", "product_card"), ("what is running low", "report", "bar_chart"), ("what is my stock worth", "report", "metrics"), ("how is my shop doing", "report", "metrics"),
    ("hello", "prose", None), ("add karo", "clarification", None), ("5 curd aa gaye", "preview", None), ("MILK", "product_detail", "product_card"),
])
def test_a_reply_says_how_it_wants_to_be_drawn(shop, line, kind, visual):
    reply = Talk()(line)
    assert (reply["response_kind"], (reply["visual"] or {}).get("type")) == (kind, visual)


# ---------------------------------------------------------------------------
# A part of the shop
# ---------------------------------------------------------------------------

PARTS = [
    ("low", {"category": "Dairy"}, ["Milk", "Butter"], ["Lays", "Atta", "Curd"]), ("low", {"supplier": "Metro"}, ["Atta"], ["Lays", "Amul"]), ("out", {"place": "Cold Room"}, ["Butter"], ["Milk", "Curd"]),
    ("low", {"except": ["Dairy"]}, ["Atta", "Lays"], ["Amul"]), ("products", {"except": ["Snacks", "Dairy"]}, ["Tata Salt", "Atta"], ["Parle", "Amul", "Curd"]), ("price", {"above": 30, "below": 100}, ["Milk", "Parle", "Curd", "Mystery"], ["Butter", "Lays", "Atta"]),
    ("stock", {"below": 10}, ["Milk", "Butter", "Atta", "Lays"], ["Mystery", "Parle"]), ("cheapest", {"category": "Grocery"}, ["Tata Salt 1kg: ₹28"], ["Lays"]), ("costliest", {}, ["Amul Butter 500g: ₹275"], []),
    # 200*85 + 3*20 + 10*50 = 17,560. And 100 of the 120 salt are in Godown, with 8 atta.
    ("worth", {"category": "Snacks"}, ["₹17,560"], []), ("stock", {"place": "Godown"}, ["108"], ["128"]), ("stock", {"things": things(SALT), "place": "Front Shelf"}, ["20"], ["120"]),
    ("expiring", {"category": "Dairy", "days": 60}, ["Milk", "Curd"], ["Parle"]), ("not_selling", {"category": "Grocery"}, ["Salt", "Atta"], ["Lays", "Curd"]),
]


@pytest.mark.parametrize("about, more, there, absent", PARTS, ids=[f"{a} {next(iter(m), 'all')}" for a, m, _, _ in PARTS])
def test_what_was_said_about_which_part_is_never_dropped(shop, about, more, there, absent):
    """"Low stock in Dairy" once answered for the whole shop."""
    said = re.sub(r"[*]", "", asked(about, **more)["answer"]).replace(" is ", ": ")
    assert not [p for p in there if p not in said] and not [p for p in absent if p in said], said


@pytest.mark.parametrize("about, per, first", [("worth", "category", "Snacks has the most: ₹17,560"), ("low", "supplier", "Amul Distributors has the most: 2"), ("stock", "place", "Front Shelf has the most: 239")])
def test_groups_are_held_against_each_other(shop, about, per, first):
    assert first in words_of(asked(about, per=per))


# Was wrong once. answers._by_group has a figure for stock and worth, and gives the pieces for all else: 'which category leaves me the most' - 'Grocery has the most: 128 pieces'
@pytest.mark.parametrize("about", ["profit_each", "price", "days_left"])
def test_a_group_is_asked_about_one_thing_and_not_answered_with_another(shop, about):
    said = words_of(asked(about, per="category", rank="most"))
    assert "pieces" not in said, said


# Was wrong once. answers._by_group: 'Dairy has the most: 0 products', when there is nothing of the kind
@pytest.mark.parametrize("about", ["too_much", "low"])
def test_nothing_in_any_group_is_nothing(about):
    open_shop([product("Tea", 50, category="Drinks"), product("Mug", 40, category="Home")], transactions=[moved(p, 2, days=d) for p in ("tea", "mug") for d in range(1, 30)])
    assert "has the most" not in words_of(asked(about, per="category"))


# Was wrong once. answers._worth does not look at rank: 'which one do I have the most of' gets the pieces of the whole shop
@pytest.mark.parametrize("rank, name", [("most", PARLE), ("least", BUTTER)])
def test_what_there_is_most_of_has_a_name(shop, rank, name):
    assert name in words_of(asked("stock", rank=rank))




# Was wrong once. reader._placed makes the category of the first name and leaves the second a thing, so one is looked for inside the other: 'Lays is low in Dairy'. What is only in the first is dropped
@pytest.mark.parametrize("about, there", [("stock", [MILK, CURD, PARLE, LAYS]), ("low", [MILK, BUTTER, LAYS])])
def test_two_categories_in_one_question_are_both_answered(shop, about, there):
    reply = asked(about, "dairy and snacks please tell me", things=things("Dairy", "Snacks"))
    assert not [name for name in there if name not in reply["answer"]] and "Lays Magic Masala is low in Dairy" not in words_of(reply)


# Was wrong once. reader._placed makes the category of the first name and leaves the second a thing, so one is looked for inside the other: 'Lays is low in Dairy'. What is only in the first is dropped
def test_a_category_and_a_product_in_one_question_are_both_answered(shop):
    reply = asked("stock", "how much dairy and how much salt", things=things("Dairy", SALT))
    assert MILK in reply["answer"] and SALT in reply["answer"]


# Was wrong once. reader._placed makes the category of the first name and leaves the second a thing, so one is looked for inside the other: 'Lays is low in Dairy'. What is only in the first is dropped. The card adds to the dairy only
def test_a_change_to_two_categories_is_a_card_for_both(shop):
    card = card_of(Talk()("add 5 to all dairy and snacks", read={"do": "stock_in", "every": "all", "things": things("Dairy", "Snacks"), "amount": 5}))
    assert {t["name"] for t in card["targets"]} == {MILK, BUTTER, CURD, PARLE, LAYS, BOX}


# Was wrong once. asks.ask_from makes str() of a list: "['Dairy', 'Snacks'] is not one of your categories"
def test_two_categories_in_a_list_are_no_name_with_brackets(shop):
    assert "['" not in asked("low", category=["Dairy", "Snacks"])["answer"]


def test_a_part_that_is_not_there_is_named(shop):
    said = words_of(asked("low", category="Electronics"))
    assert "Electronics" in said and "Dairy" in said and "Lays" not in said


def test_two_words_for_one_thing_in_the_shop_are_asked_about(shop):
    said = words_of(asked("low", place="room shelf"))
    assert "Which" in said or "can't find" in said


# ---------------------------------------------------------------------------
# One product
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("about, name, said", [
    ("price", MILK, "sells for ₹60"), ("cost", MILK, "costs you ₹50"), ("cost", BOX, "No buying price is written down"), ("profit_each", MILK, "₹10 on each"), ("profit_each", BOX, "has no buying price"),
    ("place", SALT, "Godown (100) and Front Shelf (20)"), ("place", MILK, "is in Front Shelf"), ("place", BUTTER, "is finished, so it is not kept anywhere"), ("supplier", MILK, "comes from Amul Distributors"),
    ("supplier", BOX, "No supplier is written down"), ("worth", CURD, "₹1,575"), ("days_left", MILK, "days: 6 left"), ("days_left", LAYS, "is not selling now, and 3 are left"), ("days_left", BUTTER, "already finished"),
    ("stock", BUTTER, "is finished"), ("stock", ATTA, "20 more are on order"), ("expiring", MILK, "expires in 3 days"), ("expiring", CURD, "is fine: it expires on"), ("expiring", ATTA, "No expiry date is written down"),
])
def test_one_figure_of_one_product_is_one_sentence(shop, about, name, said):
    assert said in words_of(asked(about, things=things(name)))


def test_what_is_kept_aside_is_said():
    open_shop([product("Mug", 10, held_quantity=4)])
    assert "4 of them are kept aside" in words_of(Talk()("how many mug do i have"))


# Was wrong once. facts.product_from: (quantity - held) / rate is below zero when more is promised than is there; days_text says 'today', the forecast for old apps says -7.5 days
def test_more_promised_than_there_is_is_not_less_than_no_days():
    open_shop([product("Mug", 10, held_quantity=25)], transactions=[moved("mug", 2, days=d) for d in range(1, 30)])
    from facts import fact_store

    assert fact_store.get(SHOP).products[0].days_of_supply >= 0


def test_packs_are_shown_as_the_shop_counts_them():
    open_shop([product("Tile", 53, pack_unit="box", units_per_pack=10)])
    assert "53 pieces (5 box 3 pcs)" in words_of(Talk()("how many tile do i have"))


# ---------------------------------------------------------------------------
# Shops that are new, small, or do not write things down
# ---------------------------------------------------------------------------

EVERYDAY = ["kya kam hai", "kya khatam hai", "what should i order", "best sellers", "aaj ki bikri", "aaj ka profit", "who owes me money", "whom do i have to pay", "what is my stock worth", "dead stock", "how is my shop doing", "how do i grow my business",
            "what is expiring soon", "what will finish first", "show all products", "how many products do i have", "is mahine kitna kharcha hua", "what is on order", "aaj kya aaya", "what sells at a loss", "which products earn most",
            "which product is cheapest", "how many bills today", "aaj kitna paisa aaya", "hello", "help", "bye", "stock worth by category", "overstock", "what has expired", "what sells least", "add karo", "order karo", "restock all low stock items back to their minimum"]


@pytest.mark.parametrize("line", EVERYDAY)
def test_a_shop_with_nothing_in_it_gets_a_kind_answer(line):
    open_shop([])
    reply = Talk()(line)
    assert reply["answer"] and not re.search(r"₹[1-9]", reply["answer"]) and reply["pending_action"] is None
    assert "Traceback" not in reply["answer"]


@pytest.mark.parametrize("line", EVERYDAY)
def test_a_shop_with_one_product_and_no_records_is_answered(line):
    open_shop([product("Tea", 5)])
    reply = Talk()(line)
    assert reply["answer"] and "None" not in reply["answer"]


def test_nothing_written_down_is_not_nothing_sold():
    open_shop([product(f"Item {n}", 5) for n in range(30)])
    talk = Talk()
    assert "No sales are written down yet" in words_of(talk("sales today"))
    for line in ("dead stock", "what will finish first"):
        said = words_of(talk(line))
        assert "Abhi nahi bata sakti" in said or "can't tell yet" in said, said
    assert "No buying price" in words_of(open_shop([product("Tea", 5, cost=0)]) and Talk()("which products earn most"))


def test_a_day_without_a_bill_says_so():
    open_shop([product("Tea")], invoices=[bill(sold("tea", 1, 900), days=1)])
    assert words_of(Talk()("sales today")) == "No bills today yet."


def without_its_bills(line):
    """What is said while the database does not give the bills out."""
    from facts import fact_store

    open_shop([product("Tea")], invoices=[bill(sold("tea", 1, 900), to="Asha", paid=0)])
    fact_store.get(SHOP).bills_loaded = False
    fact_store.get(SHOP).invoices = []
    return words_of(Talk()(line))


@pytest.mark.parametrize("line", ["who owes me money", "sales today", "best sellers", "how much did i earn today", "how many bills today"])
def test_bills_that_cannot_be_read_are_not_no_bills(line):
    """"Nobody owes you anything" would be a lie."""
    said = without_its_bills(line)
    assert "can't open your bills" in said or "khul nahi rahe" in said, said


# Was wrong once. answers._paid_in and _i_owe do not look at bills_loaded: 'no payment is written down', 'there are no purchase bills in the app'
@pytest.mark.parametrize("line", ["aaj kitna paisa aaya", "whom do i have to pay"])
def test_nor_no_payments(line):
    said = without_its_bills(line)
    assert "can't open your bills" in said or "khul nahi rahe" in said, said


# ---------------------------------------------------------------------------
# Going bad
# ---------------------------------------------------------------------------


def test_expired_and_expiring_are_told_apart(shop):
    reply = Talk()("what is expiring soon")
    assert "S1" not in reply["answer"], "recalled goods are gone already"
    assert "L1" not in reply["answer"] and "C1" not in reply["answer"]
    assert words_of(Talk()("what has expired")).startswith("Parle-G 800g has expired. Take it off the shelf")


def test_today_is_the_last_good_day(clock):
    clock(ist(2026, 12, 22, 1, 30))
    batch = {"id": "b", "productId": "tea", "productName": "Tea", "batchNumber": "B", "quantity": 5, "status": "active"}
    open_shop([product("Tea")], batches=[{**batch, "expiryDate": ist(2026, 12, 22, 5, 30)}])
    assert "expires today" in words_of(Talk()("what is expiring soon"))
    # Half past eleven at night in India is still the 21st, though it is the 21st in London, too.
    open_shop([product("Tea")], batches=[{**batch, "expiryDate": ist(2026, 12, 21, 23, 30)}])
    assert "has expired" in words_of(Talk()("what has expired"))


def test_without_dates_it_says_where_to_write_them():
    open_shop([product("Tea")])
    reply = Talk()("what is expiring soon")
    assert "No expiry dates are written down" in words_of(reply) and reply["actions"][0]["open"] == "batchTracking"


# ---------------------------------------------------------------------------
# Money in the shop's own currency
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("symbol, shown", [("₹", "₹3,28,381.20"), ("$", "$328,381.20"), ("AED", "AED328,381.20"), ("INR", "INR3,28,381.20")])
def test_amounts_look_like_those_on_the_shops_bills(symbol, shown):
    open_shop([product("Gold", 1, price=328381.2)], company={"settings": {"billing": {"currencySymbol": symbol}}})
    assert shown in Talk()("price of gold")["answer"]


# Was wrong once. answers.num cuts money.money(...) at the first dot: with the symbol 'Rs.' every count disappears ('Tea ke  piece hain')
@pytest.mark.parametrize("line, part", [("tea kitna hai", "Tea ke 1,234 piece"), ("what is my stock worth", "| 1,234 |")])
def test_a_symbol_with_a_dot_does_not_eat_the_numbers(line, part):
    """Many shops write "Rs." for it, and money.py knows that spelling."""
    open_shop([product("Tea", 1234)], company={"settings": {"billing": {"currencySymbol": "Rs."}}})
    assert part in Talk()(line)["answer"].replace("*", "")


def test_a_product_without_a_price_is_not_free():
    open_shop([product("Tea", 5, price=0, cost=0)])
    assert "No price is written down" in words_of(Talk()("price of tea"))


# ---------------------------------------------------------------------------
# A sum at the counter
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("form, said", [
    ({"things": [{"name": MILK, "qty": 2}, {"name": SALT, "qty": 1}]}, "That comes to ₹148."), ({"things": [{"name": MILK, "qty": 2}], "amount": 500}, "Give back ₹380 from ₹500"),
    ({"things": [{"name": MILK, "qty": 2}], "amount": 100}, "You need ₹20 more"), ({"things": [{"name": "frooti", "qty": 2}]}, "Frooti is not in your list"), ({"things": []}, "What did they take"),
])
def test_what_it_comes_to_and_what_to_give_back(shop, form, said):
    assert said in words_of(Talk()("2 of this and 1 of that, 500 or 100 given, how much", read={"do": "sum", **form}))


def test_which_one_is_asked_in_the_middle_of_a_sum(shop):
    talk = Talk()
    assert "Which amul" in words_of(talk("2 amul how much is it", read={"do": "sum", "things": [{"name": "amul", "qty": 2}]}))
    assert "₹120" in words_of(talk("milk"))


# ---------------------------------------------------------------------------
# Ordering what is needed
# ---------------------------------------------------------------------------


def test_what_is_on_its_way_or_written_down_is_not_ordered_twice():
    sells = [moved(p, 3, days=d) for d in range(1, 40) for p in ("tea", "salt", "milk")]
    orders = [{"id": "sent", "status": "sent", "expectedDate": ago(-2), "items": [{"productId": "tea", "quantity": 500, "receivedQuantity": 0}]},
              {"id": "draft", "status": "draft", "expectedDate": ago(-2), "items": [{"productId": "salt", "quantity": 500}]}]
    open_shop([product("Tea", 2), product("Salt", 2), product("Milk", 2)], transactions=sells, purchase_orders=orders)
    reply = Talk()("what should i order")
    assert re.search(r"Buy \d+ Milk", words_of(reply)) and "Salt is written, but not sent" in words_of(reply) and "| **Tea**" not in reply["answer"]


def test_an_order_everybody_forgot_does_not_keep_a_shelf_empty():
    """Two weeks late, it is not coming any more."""
    old = {"id": "old", "status": "sent", "expectedDate": ago(20), "items": [{"productId": "tea", "quantity": 500, "receivedQuantity": 0}]}
    open_shop([product("Tea", 0)], transactions=[moved("tea", 3, days=d) for d in range(5, 40)], purchase_orders=[old])
    assert "Tea" in words_of(Talk()("what should i order"))


def test_everything_that_needs_buying_is_one_card(shop):
    card = card_of(Talk()("order everything that needs buying"))
    assert {t["name"] for t in card["targets"]} >= {MILK, BUTTER, LAYS} and all(t["change"] > 0 for t in card["targets"])
    assert not {CURD, PARLE} & {t["name"] for t in card["targets"]}


def test_the_whole_shop_is_not_changed_with_one_sentence(shop):
    for form in ({"do": "stock_out", "every": "all", "amount": 5}, {"do": "stock_in", "every": "all", "amount": 5}):
        reply = Talk()("take 5 of everything in the shop", read=form)
        assert reply["pending_action"] is None and "whole shop at once" in reply["answer"]


def test_a_group_can_be_changed_together(shop):
    talk = Talk()
    card = card_of(talk("dairy mein sab mein 5 add karo", read={"do": "stock_in", "every": "all", "category": "Dairy", "amount": 5}))
    assert {t["name"]: (t["before"], t["after"]) for t in card["targets"]} == {MILK: ("6", "11"), BUTTER: ("0", "5"), CURD: ("45", "50")}
    talk("haan")
    assert [stock(SHOP, n) for n in (MILK, BUTTER, CURD, SALT)] == [11, 5, 50, 120]


def test_nothing_that_fits_is_said_and_nothing_is_made(shop):
    """"Add 10 pieces for all low stock" once made a product called "pieces"."""
    open_shop([product("Tea", 500)])
    reply = Talk()("10 daal do jo kam hai sab mein", read={"do": "stock_in", "every": "low", "amount": 10})
    assert reply["pending_action"] is None and len(local_shop.rows(SHOP, "products")) == 1


# ---------------------------------------------------------------------------
# With the app
# ---------------------------------------------------------------------------


def test_every_page_a_button_opens_is_a_page_of_the_app(chemist):
    """The app quietly drops a button for a page it does not know."""
    with open(os.path.join(os.path.dirname(__file__), "..", "handbook.json"), encoding="utf-8") as handle:
        pages = {name for p in json.load(handle)["pages"] for name in (p["id"], *p.get("was", ()))}
    local_shop.shop(chemist)["expenses"] = [{"category": "rent", "amount": 5, "expenseDate": ago(0), "status": "paid"}]
    opened = {}
    shops = [chemist, "nothing_there"]
    open_shop([], shop="nothing_there")
    for name in shops:
        for about in asks.ABOUT:
            for more in ({}, {"things": things("Dolo")}, {"when": "last_days", "days": 30}):
                import phrases

                phrases.forget()
                for button in Talk(name)("show me that thing please", read={"do": "look", "about": about, **more})["actions"] or []:
                    if "open" in button:
                        opened[button["open"]] = about
        for line in ("order 5 dolo 650 tablet", "yes"):
            Talk(name)(line)
    assert opened and not set(opened) - pages, {k: v for k, v in opened.items() if k not in pages}


def test_every_page_a_button_could_open_is_in_the_code_as_one_of_the_app():
    """Also the ones no answer above happened to show."""
    here = os.path.join(os.path.dirname(__file__), "..")
    with open(os.path.join(here, "handbook.json"), encoding="utf-8") as handle:
        pages = {name for p in json.load(handle)["pages"] for name in (p["id"], *p.get("was", ()))}
    for name in ("answers.py", "nova.py", "talk.py", "advice.py", "changes.py", "chips.py"):
        with open(os.path.join(here, name), encoding="utf-8") as handle:
            assert not set(re.findall(r'"open": "(\w+)"', handle.read())) - pages, name


def test_the_evidence_counts_what_was_looked_at(shop):
    reply = Talk()("what is running low")
    assert reply["evidence"]["records"] == [{"kind": "products", "count": 8}]
    assert {"kind": "bills", "count": 2} in Talk()("sales in the last 30 days", maybe={"do": "look", "about": "sales", "when": "last_days", "days": 30})["evidence"]["records"]


def test_the_rows_behind_a_list_are_the_products_on_it(chemist):
    low = Talk(chemist)("kya kam hai")
    assert {i["name"] for i in low["items"]} == {p[1] for p in medical.P if p[2] <= p[3]}
    assert all(i["stock"] <= i["threshold"] for i in low["items"])


def test_a_long_list_is_cut_and_says_how_many_more():
    open_shop([product(f"Item {n:02}", 1, min_threshold=5) for n in range(45)])
    reply = Talk()("what is running low")
    assert reply["answer"].count("\n| **Item") == 20 and "25 more" in reply["answer"] and len(reply["items"]) == 20


def test_no_answer_shows_the_id_of_anything(chemist):
    for line in EVERYDAY:
        shown = Talk(chemist)(line)["answer"]
        assert not re.search(r"\bm_\w+|\bs\d+\b|vendorId|None|nan\b", shown), (line, shown)
    assert "m_dolo" in everything(Talk(chemist)("dolo 650 tablet kitna hai")["items"])
