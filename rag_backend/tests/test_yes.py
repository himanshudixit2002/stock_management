"""Nothing in a shop changes without a yes, and a yes does what its card said, once.

A wrong answer can be laughed off. Stock that moved by itself cannot, so these come first.
"""

import asyncio
import time

import nova
import pending
import pytest
from asks import IN_APP
from conftest import SHOP, Talk, card_of, everything, moved, open_shop, options_of, product, stock, words_of
from facts import fact_store
from pending import pending_actions

import local_shop
import model

MAGGI = "Maggi 2-Minute Noodles 70g"
YES = {"do": "yes"}


@pytest.fixture
def talk(grocery):
    return Talk(grocery)


def put_twenty_maggi(talk):
    """A card for twenty more Maggi, of which there are 48. Returns its id."""
    return card_of(talk("20 maggi add karo"))["action_id"]


# ---------------------------------------------------------------------------
# Only a yes, and only once
# ---------------------------------------------------------------------------


def test_nothing_moves_until_the_yes_and_then_it_moves_once(talk, grocery):
    reply = talk("20 maggi add karo")
    assert reply["executed_actions"] == [] and stock(grocery, "maggi") == 48
    done = talk("haan")
    assert done["response_kind"] == "executed" and stock(grocery, "maggi") == 68
    assert "68" in words_of(done)
    again = talk("haan")
    assert again["executed_actions"] == [] and stock(grocery, "maggi") == 68


@pytest.mark.parametrize("said", [
    "haan", "haan ji", "yes yes", "ok kar do", "theek hai kar do", "bilkul", "हाँ कर दो", "जी हाँ", "go ahead", "haan bhai kar do na", "ekdum pakka", "Yes.", "CONFIRM",
])
def test_a_plain_yes_is_enough(talk, grocery, said):
    put_twenty_maggi(talk)
    talk(said)
    assert stock(grocery, "maggi") == 68


@pytest.mark.parametrize("said", [
    "tees kar do", "haan lekin 20", "haan par rate kya hai", "yes add 30", "ok but how much is parle g", "maggi kar do", "haan aur maggi bhi",
    "haan?? kya", "delete kar do", "good day wala", "yes yes yes yes yes yes yes yes", "👍", "ho jayega kya", "yes, but tomorrow", "sab theek hai kya",
])
def test_whatever_only_sounds_like_a_yes_moves_nothing(talk, grocery, said):
    """Also when the model takes it for one. It once took "good day wala" for a yes."""
    put_twenty_maggi(talk)
    model.stand_in(talk.model(read=YES))
    reply = asyncio.run(nova.turn(talk.line(said), fact_store.get(grocery)))
    assert reply["executed_actions"] == [] and stock(grocery, "maggi") == 48


def test_the_model_saying_yes_only_asks_again(talk, grocery):
    put_twenty_maggi(talk)
    sure = talk("sounds alright to me then", read=YES)
    assert sure["executed_actions"] == [] and card_of(sure)["title"] == f"Add 20 {MAGGI}"
    talk("haan")
    assert stock(grocery, "maggi") == 68


def test_a_yes_the_model_hides_among_other_things_does_nothing(talk, grocery):
    put_twenty_maggi(talk)
    reply = talk("aur vim bar kitna hai", read=[YES, {"do": "look", "about": "stock", "things": [{"name": "Vim Bar 200g"}]}, YES])
    assert reply["executed_actions"] == [] and stock(grocery, "maggi") == 48


@pytest.mark.parametrize("said", ["nahi", "rehne do", "arre nahi yaar", "no, cancel that", "nahi chahiye", "रहने दो", "never mind", "bhai cancel karo", "karo mat", "band karo", "cancel"])
def test_a_no_drops_the_card_for_good(talk, grocery, said):
    put_twenty_maggi(talk)
    dropped = talk(said)
    assert dropped["pending_action"] is None and dropped["executed_actions"] == []
    talk("haan")
    assert stock(grocery, "maggi") == 48


def test_a_yes_out_of_the_blue_does_nothing(talk, grocery):
    before = local_shop.rows(grocery, "transactions")[:]
    for said in ("haan", "confirm", "ok kar do"):
        assert talk(said)["executed_actions"] == []
    assert local_shop.rows(grocery, "transactions") == before


# ---------------------------------------------------------------------------
# A tap belongs to its own card
# ---------------------------------------------------------------------------


def test_a_tap_carries_out_the_card_it_is_on(talk, grocery):
    talk("confirm", action_id=put_twenty_maggi(talk))
    assert stock(grocery, "maggi") == 68


def test_the_same_tap_twice_says_that_it_is_done_and_does_it_once(talk, grocery):
    """The connection drops, and the phone sends the yes again."""
    card = put_twenty_maggi(talk)
    first, second = talk("confirm", action_id=card), talk("confirm", action_id=card)
    assert stock(grocery, "maggi") == 68
    assert words_of(second) == words_of(first) and second["response_kind"] == "executed"


def test_two_taps_at_the_same_moment_change_it_once(talk, grocery):
    card = put_twenty_maggi(talk)

    async def both():
        line = talk.line("confirm", action_id=card)
        return await asyncio.gather(*(nova.turn(line, fact_store.get(grocery)) for _ in range(5)))

    replies = asyncio.run(both())
    assert stock(grocery, "maggi") == 68
    assert not any("nothing was changed" in r["answer"].lower() or "kuch nahi badla" in r["answer"].lower() for r in replies)


def test_a_tap_on_an_old_card_shows_the_new_one_and_changes_nothing(talk, grocery):
    old = put_twenty_maggi(talk)
    new = card_of(talk("nahi 30"))["action_id"]
    assert new != old
    reply = talk("confirm", action_id=old)
    assert reply["executed_actions"] == [] and stock(grocery, "maggi") == 48
    assert card_of(reply)["action_id"] == new and card_of(reply)["args"]["qty_change"] == 30
    talk("confirm", action_id=new)
    assert stock(grocery, "maggi") == 78


@pytest.mark.parametrize("meanwhile", ["nahi", "vim bar kitna hai"])
def test_a_tap_on_a_card_that_was_dropped_changes_nothing(talk, grocery, meanwhile):
    old = put_twenty_maggi(talk)
    talk("nahi")
    talk(meanwhile)
    reply = talk("confirm", action_id=old)
    assert reply["executed_actions"] == [] and stock(grocery, "maggi") == 48


def test_a_no_on_an_old_card_leaves_the_new_one(talk, grocery):
    old = put_twenty_maggi(talk)
    new = card_of(talk("nahi 30"))["action_id"]
    talk("cancel", action_id=old)
    talk("confirm", action_id=new)
    assert stock(grocery, "maggi") == 78


def test_a_made_up_card_number_does_nothing(talk, grocery):
    put_twenty_maggi(talk)
    assert talk("confirm", action_id="11111111-2222")["executed_actions"] == []
    assert stock(grocery, "maggi") == 48


def test_a_card_from_ten_minutes_ago_is_too_old(talk, grocery):
    pending_actions.ttl = 0.02
    card = put_twenty_maggi(talk)
    time.sleep(0.03)
    for reply in (talk("haan"), talk("confirm", action_id=card)):
        assert reply["executed_actions"] == []
    assert stock(grocery, "maggi") == 48


def test_a_question_in_between_does_not_lose_the_card(talk, grocery):
    put_twenty_maggi(talk)
    assert "40" in words_of(talk("vim bar kitna hai"))
    talk("haan")
    assert stock(grocery, "maggi") == 68


def test_a_yes_goes_to_what_was_offered_last(talk, grocery):
    """A card, then a question whose answer offers to order. "Haan" is to the offer, a tap to the card."""
    card = card_of(talk("20 vim bar add karo"))["action_id"]
    assert "mangwa" in talk("maggi kitna hai")["answer"]
    assert talk("confirm", action_id=card)["executed_actions"]
    assert stock(grocery, "vim") == 60
    talk("20 vim bar add karo")
    talk("maggi kitna hai")
    offered = talk("haan")
    assert offered["executed_actions"] == [] and card_of(offered)["tool"] == "create_purchase_order"


# ---------------------------------------------------------------------------
# Who may
# ---------------------------------------------------------------------------

_THING = {"things": [{"name": MAGGI, "qty": 2}]}
# What is wanted, the line, and the one permission it needs, by the names the app uses.
CHANGES = [
    ({"do": "stock_in", **_THING}, "canStockIn"), ({"do": "stock_out", **_THING}, "canStockOut"), ({"do": "count", **_THING}, "canAdjustStock"),
    ({"do": "order", **_THING}, "canCreatePurchaseOrders"), ({"do": "move", **_THING, "place": "Dukaan", "to_place": "Godown"}, "canTransfer"),
    ({"do": "limit", "things": [{"name": MAGGI}], "amount": 2}, "canEditProducts"),
    ({"do": "new_product", "name": "Lux Soap", "amount": 2, "things": [{"name": "Lux Soap", "qty": 2}], "place": "Dukaan"}, "canAddProducts"),
    ({"do": "payment", "party": "Sharma Traders", "amount": 2}, "canRecordPayments"), ({"do": "expense", "amount": 2, "words": "tea"}, "canManageExpenses"),
    ({"do": "price", "things": [{"name": MAGGI}], "amount": 2}, "canEditProducts"), ({"do": "remind", "party": "Sharma Traders"}, "canViewInvoices"),
    ({"do": "bill", "party": "Sharma Traders"}, "canCreateInvoices"), ({"do": "damage", **_THING}, "canDamage"),
    ({"do": "credit", "party": "Sharma Traders", "words": "stop"}, "canManageCreditLimits"),
    ({"do": "new_customer", "name": "Ravi", "phone": "9876543210"}, "canAddCustomers"), ({"do": "new_supplier", "name": "Ravi", "phone": "9876543210"}, "canAddVendors"),
    ({"do": "new_category", "name": "Frozen"}, "canManageCategories"), ({"do": "set_category", **_THING, "category": "Dairy"}, "canEditProducts"),
]
EVERYBODY = {needed for _, needed in CHANGES} | {"canViewProducts", "canViewExpenses"}
LINE = "do 2 of it for ravi 98765 43210 please"


@pytest.mark.parametrize("form, needed", CHANGES, ids=[f["do"] for f, _ in CHANGES])
def test_a_card_needs_the_same_permission_as_in_the_app(grocery, form, needed):
    refused = Talk(grocery, can=EVERYBODY - {needed})(LINE, read=form)
    assert refused["pending_action"] is None and refused["clarification_options"] is None
    assert "not allowed" in refused["answer"]
    # A payment goes on bills, and firestore.rules lets nobody near those without this.
    card_of(Talk(grocery, can={needed, "canViewInvoices"} if form["do"] == "payment" else {needed})(LINE, read=form))


def test_every_kind_of_change_is_in_that_list():
    """So that a new one cannot come without a permission."""
    assert {form["do"] for form, _ in CHANGES} | {"set_supplier"} == nova.CHANGES


@pytest.mark.parametrize("can", [None, (), ("canViewProducts", "canViewInvoices")])
def test_who_may_do_nothing_gets_no_card_and_changes_nothing(grocery, can):
    """None is a permission that could not be read. That has to mean no."""
    talk = Talk(grocery, can=can)
    assert talk("20 maggi add karo")["pending_action"] is None
    talk("haan")
    assert stock(grocery, "maggi") == 48


def test_a_permission_taken_away_after_the_card_counts(talk, grocery):
    put_twenty_maggi(talk)
    talk.can = {"canViewProducts"}
    reply = talk("haan")
    assert stock(grocery, "maggi") == 48
    assert "ijazat nahi" in reply["answer"] and not any(e["result"].get("success") for e in reply["executed_actions"])


def test_the_second_card_of_a_line_is_checked_as_well(grocery):
    talk = Talk(grocery, can={"canStockIn"})
    talk("20 maggi aaye, 30 sugar mangwa do", read=[{"do": "stock_in", "things": [{"name": MAGGI, "qty": 20}]}, {"do": "order", "things": [{"name": "Sugar 1kg", "qty": 30}]}])
    after = talk("haan")
    assert stock(grocery, "maggi") == 68 and after["pending_action"] is None
    assert local_shop.rows(grocery, "purchaseOrders") == []


def test_another_chat_of_the_same_shop_cannot_say_yes_for_me(talk, grocery):
    card = put_twenty_maggi(talk)
    other = Talk(grocery)
    for reply in (other("haan"), other("confirm", action_id=card), other("confirm")):
        assert reply["executed_actions"] == []
    assert stock(grocery, "maggi") == 48


def test_a_shop_never_sees_or_changes_what_waits_in_another(grocery):
    """The same name for the chat, the same line, the same id of the card."""
    open_shop([product("Maggi Masala", 5)], shop="rival")
    mine, theirs = Talk(grocery, session="same"), Talk("rival", session="same")
    card = put_twenty_maggi(mine)
    for reply in (theirs("haan"), theirs("confirm", action_id=card)):
        assert reply["executed_actions"] == [] and "2-Minute" not in everything(reply)
    assert stock("rival", "maggi") == 5 and stock(grocery, "maggi") == 48
    # And what one of them talked about is not what "aur uska rate" means to the other.
    mine("maggi kitna hai")
    theirs("aur uska rate?", read={"do": "look", "about": "price"})
    assert "2-Minute" not in theirs.asked[-1][1]


# ---------------------------------------------------------------------------
# What a yes does
# ---------------------------------------------------------------------------


def test_every_change_does_exactly_what_its_card_said():
    shop = [product("Tea", 20, location_quantities={"Shop": 15, "Godown": 5}), product("Salt", 9, vendor_id="v1", vendor_name="Metro"), product("Sugar", 30)]
    open_shop(shop)
    talk = Talk()

    def yes(text, form=None):
        card = card_of(talk(text, read=form))
        assert talk("haan")["response_kind"] == "executed", text
        return card

    yes("4 tea shop se nikli", {"do": "stock_out", "things": [{"name": "Tea", "qty": 4}], "place": "Shop"})
    assert local_shop.product(SHOP, "tea")["locationQuantities"] == {"Shop": 11, "Godown": 5}
    yes("3 tea godown se shop", {"do": "move", "things": [{"name": "Tea", "qty": 3}], "place": "Godown", "to_place": "Shop"})
    assert local_shop.product(SHOP, "tea")["locationQuantities"] == {"Shop": 14, "Godown": 2}
    yes("godown mein 7 tea gini", {"do": "count", "things": [{"name": "Tea", "qty": 7}], "place": "Godown"})
    tea = local_shop.product(SHOP, "tea")
    assert tea["locationQuantities"] == {"Shop": 14, "Godown": 7} and tea["quantity"] == 21
    yes("salt 12 bachne par batana", {"do": "limit", "things": [{"name": "Salt"}], "amount": 12})
    assert local_shop.product(SHOP, "salt")["lowStockThreshold"] == 12
    yes("40 salt mangwa do")
    order = local_shop.rows(SHOP, "purchaseOrders")[-1]
    assert (order["status"], order["vendorName"], [(i["productName"], i["quantity"]) for i in order["items"]]) == ("draft", "Metro", [("Salt", 40)])
    yes("naya product lux soap 38 rupaye 24 piece shop mein", {"do": "new_product", "name": "lux soap", "amount": 38, "things": [{"name": "lux soap", "qty": 24}], "place": "Shop"})
    made = local_shop.rows(SHOP, "products")[-1]
    assert (made["name"], made["sellingPrice"], made["quantity"], made["locationQuantities"]) == ("Lux Soap", 38, 24, {"Shop": 24})


def test_several_products_on_one_card_are_all_done(talk, grocery):
    card = card_of(talk("5 vim bar aur 3 dettol bik gaye", read={"do": "stock_out", "things": [{"name": "Vim Bar 200g", "qty": 5}, {"name": "Dettol Soap 125g", "qty": 3}]}))
    assert [(t["name"], t["before"], t["after"]) for t in card["targets"]] == [("Vim Bar 200g", "40", "35"), ("Dettol Soap 125g", "27", "24")]
    talk("haan")
    assert (stock(grocery, "vim"), stock(grocery, "dettol")) == (35, 24)


def test_one_that_fails_is_named_and_the_others_are_done(talk, grocery):
    talk("5 vim bar aur 3 dettol bik gaye", read={"do": "stock_out", "things": [{"name": "Vim Bar 200g", "qty": 5}, {"name": "Dettol Soap 125g", "qty": 3}]})
    local_shop.product(grocery, "k_vim")["quantity"] = 2            # sold at the counter in the meantime
    local_shop.product(grocery, "k_vim")["locationQuantities"] = {"Dukaan": 2}
    reply = talk("haan")
    assert (stock(grocery, "vim"), stock(grocery, "dettol")) == (2, 24)
    assert "Vim Bar 200g" in reply["answer"] and reply["executed_actions"][0]["result"]["failed"] == 1


def test_a_yes_works_from_what_is_there_by_then(talk, grocery):
    put_twenty_maggi(talk)
    local_shop.product(grocery, "k_maggi").update(quantity=40, locationQuantities={"Dukaan": 40})
    assert "60" in words_of(talk("haan"))
    assert stock(grocery, "maggi") == 60


def test_a_product_deleted_in_the_meantime_is_not_brought_back(talk, grocery):
    put_twenty_maggi(talk)
    rows = local_shop.rows(grocery, "products")
    rows[:] = [p for p in rows if p["id"] != "k_maggi"]
    reply = talk("haan")
    assert not any(e["result"].get("success") for e in reply["executed_actions"])
    assert "nahi badla" in reply["answer"] and not any("aggi" in p["name"] for p in local_shop.rows(grocery, "products"))


def test_an_order_goes_to_each_supplier_by_itself():
    open_shop([product("Salt", 1, vendor_id="v1", vendor_name="Metro"), product("Milk", 1, vendor_id="v2", vendor_name="Amul"), product("Atta", 1, vendor_id="v1", vendor_name="Metro")])
    talk = Talk()
    talk("order 5 salt 6 milk 7 atta", read={"do": "order", "things": [{"name": "Salt", "qty": 5}, {"name": "Milk", "qty": 6}, {"name": "Atta", "qty": 7}]})
    talk("yes")
    orders = {o["vendorName"]: {i["productName"]: i["quantity"] for i in o["items"]} for o in local_shop.rows(SHOP, "purchaseOrders")}
    assert orders == {"Metro": {"Salt": 5, "Atta": 7}, "Amul": {"Milk": 6}}


def test_selling_the_last_ones_offers_to_buy_more():
    open_shop([product("Milk", 12)], transactions=[moved("milk", 4, days=d) for d in range(1, 30)])
    talk = Talk()
    talk("10 milk bik gaye")
    after = talk("haan")
    assert after["response_kind"] == "executed" and after["expects_reply"]
    assert card_of(talk("haan"))["tool"] == "create_purchase_order"


# ---------------------------------------------------------------------------
# What the app does by itself
# ---------------------------------------------------------------------------


def test_a_card_for_the_app_is_only_carried_out_by_the_app(talk, grocery):
    card = card_of(talk("sharma ne 5000 diye"))
    assert card["runs"] == "app" and card["tool"] == IN_APP["payment"]
    reply = talk("haan")
    assert reply["executed_actions"] == [] and "Record payment" in reply["answer"]
    assert card_of(reply)["action_id"] == card["action_id"]


def test_an_app_that_cannot_do_it_is_not_sent_the_card(grocery):
    old = Talk(grocery, app=False)("sharma ne 5000 diye")
    assert old["pending_action"] is None and "app update" in old["answer"]
    # Stock is changed here, so that works in every app.
    assert card_of(Talk(grocery, app=False)("20 maggi add karo"))["tool"] == "update_stock"


def test_the_app_is_told_all_it_shows_and_nothing_of_the_inside(talk):
    card = card_of(talk("20 maggi add karo"))
    assert {"action_id", "expires_at", "title", "confirm_label", "fields", "args", "tool"} <= set(card)
    assert not {"form", "then", "tries"} & set(card)
    assert {"label": "Stock", "value": "48 → 68 pcs"} in card["fields"]


# ---------------------------------------------------------------------------
# The words for it
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("said, yes, no", [
    ("haan", True, False), ("theek hai", True, False), ("yes please", True, False), ("haan kar do", True, False), ("nahi", False, True), ("na ji", False, True),
    ("kar do na", True, False), ("theek hai baad mein", False, False), ("nahi 30", False, False), ("nahi parle g", False, False), ("invoice no", False, False),
    ("no make it thirty", False, False), ("maggi nahi parle g", False, False), ("", False, False), ("hello", False, False), ("20", False, False), ("hoy", True, False),
])
def test_a_yes_and_a_no_are_told_apart(said, yes, no):
    assert (pending.is_confirmation(said), pending.is_cancellation(said)) == (yes, no)


def test_no_word_is_both():
    for word in pending._YES | pending._NO:
        assert not (pending.is_confirmation(word) and pending.is_cancellation(word)), word


# ---------------------------------------------------------------------------
# Questions that are not a yes-or-no
# ---------------------------------------------------------------------------


# Was wrong once. changes.answered takes the no for the name (nova.to_the_screen asks it first): 'cancel' becomes a product called Cancel
@pytest.mark.parametrize("ask, form", [("add a new product", None), ("kharcha 500 hua", {"do": "expense", "amount": 500}), ("naya customer jodo", {"do": "new_customer"})], ids=["product", "expense", "customer"])
@pytest.mark.parametrize("said", ["nahi", "cancel", "rehne do"])
def test_a_question_for_a_name_can_be_cancelled(talk, ask, form, said):
    assert talk(ask, read=form)["response_kind"] == "clarification"
    reply = talk(said)
    assert reply["response_kind"] == "prose" and not reply["expects_reply"], reply["answer"]


# Was wrong once. changes.answered: a yes, or a tap on an old card's button, is taken for the name of the new product
@pytest.mark.parametrize("said", ["haan", "ok", "confirm"])
def test_a_yes_is_not_the_name_of_a_product(talk, said):
    talk("add a new product")
    assert said.lower() not in words_of(talk(said)).lower()


def test_a_question_about_which_product_can_be_cancelled(talk, grocery):
    assert options_of(talk("5 amul aa gaye"))
    dropped = talk("rehne do")
    assert not dropped["expects_reply"]
    assert talk("haan")["pending_action"] is None and stock(grocery, "butter") == 11


# ---------------------------------------------------------------------------
# Half a yes
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("said", ["accha", "ok", "theek hai", "good", "sahi hai", "ठीक है"])
def test_ok_to_the_card_is_a_yes_and_ok_to_something_else_is_not(talk, grocery, said):
    """People say "accha" to every answer. The card was two answers ago."""
    put_twenty_maggi(talk)
    talk("kitne customer hain", read={"do": "look", "about": "setup"})
    asked = talk(said)
    assert stock(grocery, "maggi") == 48 and "Maggi" in everything(asked["pending_action"]) and ("Pakka" in asked["answer"] or "Sure" in asked["answer"])
    # Now it is the last thing that was said, and the same word is enough.
    talk(said)
    assert stock(grocery, "maggi") == 68


def test_a_whole_yes_still_finds_the_card(talk, grocery):
    put_twenty_maggi(talk)
    talk("kitne customer hain", read={"do": "look", "about": "setup"})
    talk("haan kar do")
    assert stock(grocery, "maggi") == 68


@pytest.mark.parametrize("said", ["sahi hai?", "ok?", "right?", "haan?", "ok 👎", "haan ❌"])
def test_a_line_that_asks_or_shakes_its_head_is_no_yes(talk, grocery, said):
    put_twenty_maggi(talk)
    talk(said, maybe=YES)
    assert stock(grocery, "maggi") == 48


@pytest.mark.parametrize("said", ["👎", "❌", "👎🏽", "I'm good", "no thanks, i am good"])
def test_a_thumb_down_is_a_no(talk, grocery, said):
    put_twenty_maggi(talk)
    assert talk(said)["pending_action"] is None
    talk("haan")
    assert stock(grocery, "maggi") == 48


def test_a_question_about_another_product_does_not_change_the_card(talk, grocery):
    put_twenty_maggi(talk)
    reply = talk("parle g hai?", maybe={"do": "look", "about": "stock", "things": [{"name": "Parle G"}]})
    assert "Parle" in reply["answer"] and "Maggi" in pending_actions.get(grocery, talk.session)["product_name"]


def test_what_cannot_be_done_takes_the_card_before_it_along(talk, grocery):
    """"Nahi, 5000 nikaalo" is refused. An "ok" after that is not for the twenty."""
    put_twenty_maggi(talk)
    refused = talk("nahi, sharma traders se 9 lakh aaye hain", read={"do": "payment", "party": "Nobody At All", "amount": 900000})
    waits = pending_actions.get(grocery, talk.session)
    talk("ok")
    talk("haan")
    assert stock(grocery, "maggi") == 48, (refused["answer"], waits)
