"""Cards the app carries out: payments, prices, damage, customers.

Nova works out what will happen and shows it; the app does it. So the sums on the card are
the ones a shopkeeper checks by hand, and what is missing is asked for one thing at a time.
"""

import json
import os

import actions
import pytest
from conftest import Talk, bill, card_of, customers, open_shop, options_of, product, sold, words_of

SALT, MILK, BUTTER, PARLE = "Tata Salt 1kg", "Amul Milk 1L", "Amul Butter 500g", "Parle-G 800g"


@pytest.fixture(autouse=True)
def shop():
    amul, metro = {"vendor_id": "v2", "vendor_name": "Amul Distributors"}, {"vendor_id": "v1", "vendor_name": "Metro Wholesale"}
    return open_shop(
        [
            product(SALT, 120, 28, 20, id="salt", category="Grocery", location_quantities={"Godown": 100, "Front": 20}, **metro), product(MILK, 6, 60, 50, id="milk", category="Dairy", location="Front", min_threshold=20, **amul),
            product(BUTTER, 0, 275, 230, id="butter", category="Dairy", location="Front", **amul), product(PARLE, 200, 85, 70, id="parle", category="Snacks", location="Front", **metro),
            product("Mystery Box", 10, 50, 0, id="mystery", category="Snacks", location="Front"),
        ],
        customers=customers("Sharma Traders", "Patel Stores", "Mehta Mart"), vendors=[{"id": "v1", "name": "Metro Wholesale"}, {"id": "v2", "name": "Amul Distributors"}, {"id": "v3", "name": "Fresh Farms"}],
        invoices=[
            # Out of order on purpose: INV-7 fell due first.
            bill(sold("salt", 1, 5000), to="Sharma Traders", paid=0, due=-3, days=10, invoiceNumber="INV-9", id="i9"), bill(sold("salt", 1, 9000), to="Sharma Traders", paid=1000, due=-30, days=40, invoiceNumber="INV-7", id="i7"),
            bill(sold("salt", 1, 700), to="Sharma Traders", due=-20, days=30, invoiceNumber="INV-8", id="i8"), bill(sold("salt", 1, 4200), to="Patel Stores", paid=0, due=10, invoiceNumber="INV-2", id="i2"),
            bill(sold("salt", 1, 50), to="Old Friend", paid=0, due=1, invoiceNumber="INV-1", id="i1"),
        ],
    )


def ask(form, line="one more thing for the shop today"):
    """What comes back when a model reads [form], for somebody who speaks English."""
    return Talk()(line, read=form)


def args(form, line="one more thing for the shop today"):
    return card_of(ask(form, line))["args"]


def fields(reply):
    return {f["label"]: f["value"] for f in card_of(reply)["fields"]}


# ---------------------------------------------------------------------------
# Payments
# ---------------------------------------------------------------------------


def test_a_payment_clears_the_oldest_bill_first():
    """They owe 8,000 on INV-7 and 5,000 on INV-9. 10,000 clears the first and leaves 3,000."""
    reply = ask({"do": "payment", "party": "Sharma", "amount": 10000, "method": "upi"}, "please note sharma paid 10000 by upi")
    got = card_of(reply)["args"]
    assert [(a["invoice_id"], a["amount"]) for a in got["allocations"]] == [("i7", 8000), ("i9", 2000)]
    assert (got["method"], got["amount"], got["owed_after"]) == ("upi", 10000, 3000)
    assert fields(reply) == {"Paid by": "UPI", "Goes to": "INV-7 (₹8,000), INV-9 (₹2,000)", "Still to pay": "₹3,000"}


@pytest.mark.parametrize("said, method", [("gpay", "upi"), ("PhonePe", "upi"), ("credit card", "card"), ("NEFT", "bank"), ("check", "cheque"), ("nagad", "cash"), ("", "cash"), ("two goats", "cash")])
def test_every_way_of_paying_becomes_one_the_app_knows(said, method):
    """Those of record_payment_sheet.dart. The day book counts the cash in the drawer by them."""
    assert args({"do": "payment", "party": "Sharma", "amount": 100, "method": said}, f"please note 100 from sharma {said}")["method"] == method


@pytest.mark.parametrize("line", ["patel ne poora hisaab chukta kar diya", "patel cleared everything", "patel ne sara paisa de diya"])
def test_all_of_it_is_all_they_owe(line):
    got = args({"do": "payment", "party": "Patel Stores", "words": "full"}, line)
    assert (got["amount"], got["owed_after"]) == (4200, 0)


def test_paise_add_up():
    open_shop([product("Tea")], customers=customers("Asha"), invoices=[bill(sold("tea", 1, 0.1), to="Asha", paid=0, due=-d, days=d) for d in (3, 2, 1)] + [bill(sold("tea", 1, 33.33), to="Asha", paid=0)])
    got = args({"do": "payment", "party": "Asha", "words": "full"}, "asha paid in full")
    assert got["amount"] == 33.63 and round(sum(a["amount"] for a in got["allocations"]), 2) == 33.63 and got["owed_after"] == 0


def test_more_than_is_owed_is_questioned():
    reply = ask({"do": "payment", "party": "Sharma", "amount": 20000}, "please note sharma paid 20000")
    assert reply["pending_action"] is None and options_of(reply) == ["₹13,000"]
    assert "₹13,000" in words_of(reply) and "₹20,000" in words_of(reply)


# Was wrong once. persona.action_ask replaces the reason by 'ne kitne diye?': in Hindi nobody hears why their number was not taken
@pytest.mark.parametrize("line, form, reason", [
    ("sharma ne 20000 diye hain", {"do": "payment", "party": "Sharma", "amount": 20000}, "13,000"), ("50 doodh kharab ho gaya", {"do": "damage", "things": [{"name": MILK, "qty": 50}]}, "6"),
    ("khanna ne 500 diye hain", {"do": "payment", "party": "Khanna", "amount": 500}, "Khanna"),
], ids=["too much", "more than there is", "nobody of that name"])
def test_the_reason_is_told_in_hindi_as_well(line, form, reason):
    assert reason in ask(form, line)["answer"].split("\n")[0]


def test_a_payment_without_a_bill_is_refused():
    reply = ask({"do": "payment", "party": "Mehta Mart", "amount": 500}, "please note mehta paid 500")
    assert reply["pending_action"] is None and "owes nothing" in words_of(reply)


# ---------------------------------------------------------------------------
# Prices
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("line, form, changes", [
    ("set salt to 30", {"things": [{"name": SALT}], "amount": 30, "way": "to"}, {SALT: (28, 30)}), ("salt up by 5", {"things": [{"name": SALT}], "amount": 5, "way": "up"}, {SALT: (28, 33)}),
    ("salt 5 kam karo", {"things": [{"name": SALT}], "amount": 5, "way": "down"}, {SALT: (28, 23)}), ("dairy 5% up", {"category": "Dairy", "amount": 5, "percent": True, "way": "up"}, {MILK: (60, 63), BUTTER: (275, 288.75)}),
    ("dairy 10% off", {"category": "Dairy", "percent": 10, "way": "down"}, {MILK: (60, 54), BUTTER: (275, 247.5)}), ("amul distributors ka sab 2 up", {"supplier": "Amul", "amount": 2, "way": "up"}, {MILK: (60, 62), BUTTER: (275, 277)}),
])
def test_prices_are_worked_out(line, form, changes):
    got = args({"do": "price", **form}, f"{line} for the price please")
    assert got["field"] == "sellingPrice" and {c["name"]: (c["from"], c["to"]) for c in got["changes"]} == changes


def test_the_buying_price_is_another_price():
    reply = ask({"do": "price", "things": [{"name": PARLE}], "amount": 80, "buying": True}, "parle g now costs me 80")
    assert card_of(reply)["args"]["field"] == "costPrice" and fields(reply)["You earn on one"] == "₹5 (5.9%)"


def test_a_price_below_cost_is_shown_as_a_loss():
    reply = ask({"do": "price", "things": [{"name": PARLE}], "amount": 65}, "sell parle g at 65 from now")
    assert "loss" in card_of(reply)["warning"] and fields(reply)["You lose on one"] == "₹5"
    assert not card_of(ask({"do": "price", "things": [{"name": PARLE}], "amount": 90}, "sell parle g at 90 from now"))["warning"]


@pytest.mark.parametrize("line, form, said", [
    ("salt at 28", {"things": [{"name": SALT}], "amount": 28}, "already at"), ("salt 28 less", {"things": [{"name": SALT}], "amount": 28, "way": "down"}, "zero or below"),
    ("change some price", {"way": "to"}, "Which product"), ("salt price", {"things": [{"name": SALT}]}, "is at ₹28"),
])
def test_a_price_that_cannot_be_is_not_put_on_a_card(line, form, said):
    reply = ask({"do": "price", **form}, line + " please thanks")
    assert reply["pending_action"] is None and said in words_of(reply)


def test_a_hundred_prices_at_once_are_enough():
    open_shop([product(f"Item {n}", category="Many") for n in range(101)])
    assert "101" in words_of(ask({"do": "price", "category": "Many", "amount": 5, "percent": True, "way": "up"}, "many 5% up please"))


# ---------------------------------------------------------------------------
# Damage, bills, credit
# ---------------------------------------------------------------------------


def test_damage_asks_on_which_shelf_and_shows_the_loss():
    talk = Talk()
    asked = talk("2 salt packets broke", read={"do": "damage", "things": [{"name": SALT, "qty": 2}], "words": "broken"})
    assert options_of(asked) == ["Godown", "Front"]
    reply = talk("front")
    assert card_of(reply)["args"] == {"product_id": "salt", "product": SALT, "quantity": 2, "location": "Front", "reason": "Broken"}
    assert fields(reply)["Loss"] == "₹40" and fields(reply)["Stock"] == "120 → 118"


@pytest.mark.parametrize("words, reason", [("expired", "Expired"), ("kharab ho gaya", "Spoiled"), ("toot gaya", "Broken"), ("leak", "Leaked"), ("", "Damaged")])
def test_how_it_was_damaged_is_written_down(words, reason):
    assert args({"do": "damage", "things": [{"name": MILK, "qty": 3}], "words": words}, "3 milk are gone")["reason"] == reason


def test_more_damaged_than_there_is_cannot_be():
    assert "only 6" in words_of(ask({"do": "damage", "things": [{"name": MILK, "qty": 50}]}, "50 milk damaged"))
    assert "nothing to take off" in words_of(ask({"do": "damage", "things": [{"name": BUTTER, "qty": 1}]}, "1 butter damaged"))


def test_a_bill_carries_its_items_and_says_what_is_missing():
    reply = ask({"do": "bill", "party": "Sharma", "things": [{"name": MILK, "qty": 2}, {"name": SALT, "qty": 3}]}, "bill sharma for 2 milk and 3 salt")
    got = card_of(reply)["args"]
    assert got["customer"] == "Sharma Traders" and [(i["product_id"], i["quantity"]) for i in got["items"]] == [("milk", 2), ("salt", 3)]
    short = card_of(ask({"do": "bill", "party": "Nobody Known", "things": [{"name": MILK, "qty": 50}, {"name": "frooti", "qty": 1}]}, "bill 50 milk 1 frooti"))
    assert all(part in short["warning"] for part in ("Not enough in stock: Amul Milk 1L", "frooti", "Nobody Known"))


def test_credit_is_stopped_allowed_and_limited():
    assert args({"do": "credit", "party": "Sharma", "words": "stop"})["credit_hold"] is True
    assert args({"do": "credit", "party": "Sharma", "words": "allow"})["credit_hold"] is False
    reply = ask({"do": "credit", "party": "Sharma", "amount": 9000}, "sharma limit 9000")
    assert card_of(reply)["args"]["credit_limit"] == 9000 and "already owe more" in card_of(reply)["warning"]


def test_a_name_only_on_old_bills_is_no_customer_with_a_limit():
    assert "not saved as a customer" in words_of(ask({"do": "credit", "party": "Old Friend", "words": "stop"}))


# ---------------------------------------------------------------------------
# New names, and where things belong
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("form, wanted", [
    ({"do": "new_customer", "name": "ravi kumar", "phone": "+91 98765 43210"}, {"name": "Ravi Kumar", "phone": "9876543210"}), ({"do": "new_supplier", "name": "Metro Foods", "phone": "9820011111"}, {"name": "Metro Foods", "phone": "9820011111"}),
    ({"do": "new_category", "name": "frozen"}, {"name": "Frozen"}), ({"do": "set_category", "things": [{"name": PARLE}], "category": "Grocery"}, {"category": "Grocery"}),
    ({"do": "set_supplier", "things": [{"name": MILK}], "supplier": "Fresh"}, {"supplier": "Fresh Farms"}), ({"do": "expense", "amount": 12000, "words": "rent", "method": "bank"}, {"category": "rent", "amount": 12000, "method": "bank"}),
    ({"do": "expense", "amount": 2200, "words": "bijli"}, {"category": "utilities"}), ({"do": "expense", "amount": 90, "words": "chai"}, {"category": "other", "label": "Chai"}),
    ({"do": "remind", "party": "Sharma"}, {"total_due": 13000, "overdue_count": 2, "customer": "Sharma Traders"}),
], ids=["customer", "supplier", "category", "set category", "set supplier", "rent", "light", "tea", "remind"])
def test_a_card_says_what_was_said(form, wanted):
    got = args(form, "ravi kumar +91 98765 43210, metro foods 9820011111, 12000 or 2200 or 90 please")
    assert {k: got[k] for k in wanted} == wanted


@pytest.mark.parametrize("form, said", [
    ({"do": "new_customer", "name": "sharma traders"}, "already have"), ({"do": "new_category", "name": "dairy"}, "already have"), ({"do": "new_supplier", "name": "Metro Wholesale"}, "already have"),
    ({"do": "set_category", "things": [{"name": MILK}], "category": "Dairy"}, "already in"), ({"do": "remind", "party": "Mehta"}, "owes nothing"),
], ids=["customer", "category", "supplier", "set category", "remind"])
def test_what_is_so_already_is_not_done_again(form, said):
    reply = ask(form)
    assert reply["pending_action"] is None and said in words_of(reply)


def test_a_phone_number_is_asked_for_until_it_is_one():
    talk = Talk()
    assert "phone number" in words_of(talk("add customer ravi please", read={"do": "new_customer", "name": "Ravi"}))
    assert talk("98765", maybe={"do": "new_customer", "name": "Ravi", "phone": "98765"})["pending_action"] is None
    assert card_of(talk("98765 43210"))["args"] == {"name": "Ravi", "phone": "9876543210"}


def test_a_supplier_nobody_saved_is_named_and_the_others_are_offered():
    talk = Talk()
    asked = talk("milk now comes from zed foods", read={"do": "set_supplier", "things": [{"name": MILK}], "supplier": "Zed Foods"})
    assert words_of(asked).startswith("Zed Foods is not saved") and "Fresh Farms" in options_of(asked)
    assert card_of(talk("Metro Wholesale"))["args"]["supplier"] == "Metro Wholesale"


# ---------------------------------------------------------------------------
# With the app
# ---------------------------------------------------------------------------


def test_the_list_the_app_is_tested_against_is_current():
    with open(os.path.join(os.path.dirname(__file__), "..", "actions.json"), encoding="utf-8") as handle:
        assert json.load(handle) == actions.catalogue(), "run tools/export_actions.py"


def test_every_card_of_the_app_has_a_button_a_title_and_what_it_shows():
    for form in ({"do": "payment", "party": "Sharma", "amount": 10}, {"do": "expense", "amount": 10, "words": "tea"}, {"do": "remind", "party": "Sharma"}, {"do": "bill"}, {"do": "new_category", "name": "X"}):
        card = card_of(ask(form, "10 please thank you"))
        assert card["runs"] == "app" and card["title"] and card["confirm_label"] and card["fields"], form


@pytest.mark.parametrize("line", ["who owes me money", "sharma traders ka udhaar", "parle g kitna hai", "amul milk 1l kitna hai", "kya kam hai", "kya khatam hai", "what sells at a loss", "what should i order", "best sellers"])
def test_every_button_under_an_answer_leads_to_a_card(line):
    """And without the model: a tap has to work when Google does not."""
    for button in Talk()(line)["actions"] or []:
        if "prompt" in button:
            assert Talk()(button["prompt"])["response_kind"] in {"preview", "bulk_preview", "clarification"}, button


# Was wrong once. phrases.json knows 'order everything that needs buying' only for the whole shop, and no 'make a bill for 2 X': these buttons need the model
@pytest.mark.parametrize("line, form", [
    ("dairy mein kya kam hai", {"do": "look", "about": "low", "category": "Dairy"}), ("2 milk 3 salt kitna hua", {"do": "sum", "things": [{"name": MILK, "qty": 2}, {"name": SALT, "qty": 3}]}),
], ids=["order what is low in Dairy", "make a bill"])
def test_these_buttons_work_without_the_model_too(line, form):
    buttons = [b for b in Talk()(line, maybe=form)["actions"] if "prompt" in b]
    assert buttons
    for button in buttons:
        assert Talk()(button["prompt"])["pending_action"] is not None, button


def test_the_buttons_know_who_and_what_the_answer_was_about():
    owed = {b["label"]: b.get("prompt") for b in Talk()("who owes me money")["actions"]}
    assert owed["Remind Sharma Traders"] == "remind Sharma Traders to pay" and "Record payment" in owed
    assert any(b.get("open") == "reorder" for b in Talk()("kya kam hai")["actions"])
