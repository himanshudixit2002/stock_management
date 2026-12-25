"""One line after another: corrections, "and its price?", offers, two things in one breath.

What a model has to understand itself is held to in ``test_exam.py``. Here it says a fixed
thing, and what counts is what it is told and what is made of its answer.
"""

import asyncio
import json
import re

import nova
import pytest
from conftest import SHOP, Talk, bill, card_of, customers, moved, open_shop, options_of, product, sold, stock, words_of
from facts import fact_store

import local_shop

MAGGI, VIM = "Maggi 2-Minute Noodles 70g", "Vim Bar 200g"


@pytest.fixture
def talk(grocery):
    return Talk(grocery)


def look(about, *names, **more):
    return {"do": "look", "about": about, "things": [{"name": n} for n in names], **more}


def move(do, name, qty):
    return {"do": do, "things": [{"name": name, "qty": qty}]}


def on_card(reply):
    card = card_of(reply)
    return card["product_name"], card["args"].get("qty_change", card["args"].get("reorder_qty"))


# ---------------------------------------------------------------------------
# What the model is told
# ---------------------------------------------------------------------------


def told(talk):
    """What stood in the last message to the model: {heading: the rest of that line}."""
    return dict(re.findall(r"^([A-Z ]+?)(?: \(some\))?: (.*)$", talk.asked[-1][1], re.MULTILINE))


def test_the_model_hears_what_was_asked_just_before(talk):
    """"Aur uska rate?" makes no sense to somebody who was not there."""
    talk("maggi kitna hai")
    talk("aur uska rate?", read=look("price", MAGGI))
    assert json.loads(told(talk)["LAST"]) == [look("stock", MAGGI)]
    assert "THEIR LINE" in told(talk) and "They: maggi kitna hai" in talk.asked[-1][1]


def test_the_model_sees_the_card_on_the_screen_and_the_offer(talk):
    talk("20 vim bar add karo")
    talk("thoda aur sochta hoon", read={"do": "unsure"})
    assert VIM in told(talk)["ON THE SCREEN"]
    talk("nahi")
    talk("maggi kitna hai")
    talk("kuch aur bataiye na", read={"do": "unsure"})
    assert json.loads(told(talk)["NOVA OFFERED"])["do"] == "order" and "ON THE SCREEN" not in told(talk)


def test_the_answers_to_tap_are_told_to_the_model(talk):
    talk("5 amul add karo")
    talk("woh peeli wali cheez", read=move("stock_in", "Amul Butter 500g", 5))
    assert "Amul Butter 500g" in told(talk)["ON THE SCREEN"]


def test_a_new_chat_begins_with_nothing(talk, grocery):
    talk("maggi kitna hai")
    fresh = Talk(grocery)
    fresh("aur uska rate?", read={"do": "unsure"})
    assert "LAST" not in told(fresh) and "NOVA OFFERED" not in told(fresh)


def test_after_half_an_hour_the_talk_begins_anew(talk, monkeypatch):
    import memory

    talk("maggi kitna hai")
    later = memory.time.time() + memory.KEPT_SECONDS + 1
    monkeypatch.setattr(memory.time, "time", lambda: later)
    talk("aur uska rate?", read={"do": "unsure"})
    assert "LAST: []" in talk.asked[-1][1] and "NOVA OFFERED" not in told(talk)


def test_no_figure_of_the_shop_goes_to_the_model_with_a_line(talk):
    """Its names do. How much is there, what it costs and who owes what do not."""
    talk("zara dekho na kya ho raha hai", read={"do": "unsure"})
    sent = talk.asked[-1][1]
    assert MAGGI in sent and "Sharma Traders" in sent
    assert not re.search(r"\b(?:48|12500|12,500|145|560)\b", sent)


# ---------------------------------------------------------------------------
# Changing one's mind
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("said", ["nahi 30", "tees kar do", "no make it thirty", "30", "actually thirty", "नहीं तीस", "sirf 30", "30 packet"])
def test_another_number_changes_the_card(talk, grocery, said):
    """Without the model: a number is all that was said."""
    talk("20 maggi add karo")
    assert on_card(talk(said)) == (MAGGI, 30)
    talk("haan")
    assert stock(grocery, "maggi") == 78


@pytest.mark.parametrize("said", ["nahi, parle g", "no parle g", "parle g wala nahi maggi galat"])
def test_another_name_keeps_the_number(talk, said):
    talk("20 maggi add karo")
    reply = talk(said, maybe=move("stock_in", "Parle-G Biscuit 800g", 20))
    assert on_card(reply) == ("Parle-G Biscuit 800g", 20)


def test_another_name_that_fits_several_is_asked_about(talk):
    talk("20 maggi add karo")
    asked = talk("nahi, amul")
    assert asked["pending_action"] is None and len(options_of(asked)) == 3
    assert on_card(talk("ghee")) == ("Amul Ghee 500ml", 20)


def test_the_number_still_stands_when_the_model_reads_only_the_name(talk):
    talk("20 maggi add karo")
    assert on_card(talk("arre nahi woh laal wala biscuit", read={"do": "stock_in", "things": [{"name": "Parle-G Biscuit 800g"}]})) == ("Parle-G Biscuit 800g", 20)


def test_the_other_way_round(talk):
    talk("20 maggi add karo")
    assert on_card(talk("add nahi nikalna hai", read=move("stock_out", MAGGI, 20))) == (MAGGI, -20)


def test_an_amount_of_money_is_corrected_the_same_way(talk):
    talk("sharma ne 5000 diye")
    card = card_of(talk("nahi 6000"))
    assert (card["args"]["amount"], card["args"]["owed_after"]) == (6000, 6500)
    talk("maggi ka rate 15 kar do")
    assert card_of(talk("16"))["args"]["changes"][0]["to"] == 16


def test_two_numbers_are_no_correction(talk):
    """"20 nahi 30" is for the model. Guessing between two numbers is not."""
    talk("20 maggi add karo")
    assert on_card(talk("20 nahi 30", read=move("stock_in", MAGGI, 30))) == (MAGGI, 30)


# ---------------------------------------------------------------------------
# One thing at a time is asked for
# ---------------------------------------------------------------------------


def test_what_is_missing_is_asked_for_and_nothing_else(talk, grocery):
    first = talk("add karo")
    assert first["response_kind"] == "clarification" and first["expects_reply"]
    assert "aggi" in words_of(talk("maggi")) and on_card(talk("bees")) == (MAGGI, 20)
    talk("haan")
    assert stock(grocery, "maggi") == 68


@pytest.mark.parametrize("lines", [("order karo", "maggi", "50"), ("order karo", "maggi 50"), ("kuch order karna hai", "50 maggi")])
def test_a_request_can_come_in_any_pieces(talk, lines):
    for line in lines:
        reply = talk(line)
    assert on_card(reply) == (MAGGI, 50) and card_of(reply)["tool"] == "create_purchase_order"


def test_a_number_and_a_name_alone_do_not_say_what_to_do(talk):
    asked = talk("vim bar 6", read=move("stock_in", VIM, 6))
    assert asked["pending_action"] is None and options_of(asked) == ["Add", "Take out", "Order", "There are 6"]
    assert on_card(talk("nikalo")) == (VIM, -6)


def test_but_in_the_middle_of_it_they_do(talk):
    """After "take out 5 maggi", "vim bar 6" is taken out as well."""
    talk("5 maggi nikalo")
    talk("haan")
    assert on_card(talk("vim bar 6", read=move("stock_in", VIM, 6))) == (VIM, -6)


def test_a_payment_asks_who_and_then_how_much(talk):
    assert "Sharma Traders" in options_of(talk("payment aaya hai"))
    assert options_of(talk("gupta")) == ["₹4,200"]
    card = card_of(talk("do hazaar"))
    assert (card["args"]["customer"], card["args"]["amount"], card["args"]["owed_after"]) == ("Gupta General Store", 2000, 2200)


def test_an_expense_takes_both_answers_at_once(talk):
    talk("kharcha likhna hai")
    card = card_of(talk("chai pani 90"))
    assert card["args"]["amount"] == 90 and "chai" in card["args"]["label"].lower()


def test_a_new_product_asks_for_its_price_and_its_count(talk, grocery):
    assert "called" in words_of(talk("add a new product"))
    assert "price" in words_of(talk("Lux Soap"))
    assert "How many" in words_of(talk("38"))
    assert options_of(talk("24")) == ["Dukaan", "Godown"]
    card = card_of(talk("dukaan"))
    assert {k: card["args"][k] for k in ("name", "selling_price", "quantity", "location")} == {"name": "Lux Soap", "selling_price": 38, "quantity": 24, "location": "Dukaan"}
    talk("yes")
    assert stock(grocery, "lux soap") == 24


def test_a_price_and_a_count_can_be_left_for_later(talk):
    talk("add a new product")
    talk("Lux Soap")
    talk("later")
    card = card_of(talk("0"))
    assert card["args"]["quantity"] == 0 and not card["args"]["selling_price"]


def test_another_question_instead_of_the_answer_is_answered(talk, grocery):
    talk("maggi add karna tha", read={"do": "stock_in", "things": [{"name": MAGGI}]})
    assert "40" in words_of(talk("vim bar kitna hai"))
    assert stock(grocery, "maggi") == 48


# ---------------------------------------------------------------------------
# Offers
# ---------------------------------------------------------------------------


def test_a_bare_haan_takes_up_the_offer_as_a_card(talk, grocery):
    offer = talk("maggi kitna hai")
    n = re.search(r"(\d+) Maggi", words_of(offer))[1]
    card = card_of(talk("haan"))
    assert (card["tool"], card["args"]["reorder_qty"]) == ("create_purchase_order", int(n))
    assert local_shop.rows(grocery, "purchaseOrders") == []
    talk("haan")
    assert len(local_shop.rows(grocery, "purchaseOrders")) == 1


def test_the_newest_offer_counts(talk):
    talk("maggi kitna hai")
    talk("kya khatam hai")
    assert card_of(talk("haan"))["product_name"] == "Fortune Sunflower Oil 1L"


def test_an_offer_that_was_turned_down_is_gone(talk):
    talk("maggi kitna hai")
    assert not talk("nahi")["expects_reply"]
    assert talk("haan")["pending_action"] is None


def test_after_thanks_there_is_nothing_left_to_say_yes_to(talk):
    talk("maggi kitna hai")
    talk("thanks")
    assert talk("haan")["pending_action"] is None


def test_who_owes_offers_a_reminder(talk):
    assert "Yaad dila" in talk("sharma ka udhaar")["answer"]
    card = card_of(talk("haan"))
    assert card["tool"] == "remind_customer" and card["args"]["customer"] == "Sharma Traders"


def test_ordering_all_that_is_low_leaves_out_what_was_left_out(talk):
    asked = talk("dairy chhod ke kya kam hai", read={"do": "look", "about": "low", "except": ["Dairy"]})
    assert "Amul" not in asked["answer"].replace("Dairy", "")
    names = {t["name"] for t in card_of(talk("haan"))["targets"]}
    assert names and not any("Amul" in n or "Curd" in n for n in names)


# ---------------------------------------------------------------------------
# Two things in one line
# ---------------------------------------------------------------------------

BOTH = [move("stock_in", MAGGI, 20), move("order", "Sugar 1kg", 30)]


def test_two_changes_come_one_card_at_a_time(talk, grocery):
    first = talk("20 maggi aaye aur 30 sugar mangwa do", read=BOTH)
    assert on_card(first) == (MAGGI, 20) and stock(grocery, "maggi") == 48
    second = talk("haan")
    assert stock(grocery, "maggi") == 68 and on_card(second) == ("Sugar 1kg", 30)
    assert local_shop.rows(grocery, "purchaseOrders") == []
    assert talk("haan")["pending_action"] is None and len(local_shop.rows(grocery, "purchaseOrders")) == 1


def test_three_changes_all_get_their_turn(talk, grocery):
    talk("20 maggi aaye, 30 sugar mangwa do, vim ka rate 22", read=[*BOTH, {"do": "price", "things": [{"name": VIM}], "amount": 22, "way": "to"}])
    talk("haan")
    assert card_of(talk("haan"))["tool"] == "change_price"


def test_the_second_waits_while_the_first_is_corrected(talk, grocery):
    talk("20 maggi aaye aur 30 sugar mangwa do", read=BOTH)
    talk("nahi 25")
    assert on_card(talk("haan")) == ("Sugar 1kg", 30) and stock(grocery, "maggi") == 73


def test_the_second_waits_while_the_first_is_asked_about(talk):
    talk("5 amul aaye aur 30 sugar mangwa do", read=[move("stock_in", "amul", 5), BOTH[1]])
    assert on_card(talk("ghee wala")) == ("Amul Ghee 500ml", 5)
    assert on_card(talk("haan"))[0] == "Sugar 1kg"


# Was wrong once. nova.to_the_screen drops the card with everything that was to come after it, and does not say so
def test_a_no_to_the_first_does_not_lose_the_second(talk):
    talk("20 maggi aaye aur 30 sugar mangwa do", read=BOTH)
    assert "Sugar" in talk("nahi")["answer"]


# Was wrong once. nova.dropped brings up the next card after every no, also after 'cancel all' and 'sab cancel karo'
@pytest.mark.parametrize("said", ["cancel all", "sab cancel karo", "dono rehne do"])
def test_cancel_all_means_all_of_them(talk, grocery, said):
    talk("20 maggi aaye aur 30 sugar mangwa do", read=BOTH)
    assert talk(said, maybe={"do": "no"})["pending_action"] is None
    talk("haan")
    assert stock(grocery, "maggi") == 48 and local_shop.rows(grocery, "purchaseOrders") == []


def test_the_same_change_to_two_products_is_one_card(talk):
    reply = talk("20 maggi aur 10 vim bar aaye", read=[move("stock_in", MAGGI, 20), move("stock_in", VIM, 10)])
    assert {t["name"]: t["change"] for t in card_of(reply)["targets"]} == {MAGGI: 20, VIM: 10}


def test_the_same_product_twice_is_added_up(talk):
    assert on_card(talk("10 maggi aur 5 maggi aur aaye", read=[move("stock_in", MAGGI, 10), move("stock_in", MAGGI, 5)])) == (MAGGI, 15)


def test_two_questions_get_two_answers(talk):
    reply = talk("maggi kitna hai aur kisse paise lene hain batao", read=[look("stock", MAGGI), look("owed")])
    assert [s["title"] for s in reply["sections"]] == [MAGGI, "Kisse paise lene hain"]
    assert "48" in reply["sections"][0]["text"] and "12,500" in reply["sections"][1]["text"]


def test_a_question_and_a_change_are_both_dealt_with(talk, grocery):
    reply = talk("vim bar kitna hai aur 20 maggi aaye hain", read=[look("stock", VIM), move("stock_in", MAGGI, 20)])
    assert "40" in reply["answer"] and on_card(reply) == (MAGGI, 20)
    talk("haan")
    assert stock(grocery, "maggi") == 68


# ---------------------------------------------------------------------------
# When it could mean several things
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("pick", ["pehla", "the first one", "Maggi kitna hai"])
def test_what_it_might_mean_can_be_tapped(talk, pick):
    asked = talk("maggi ka dekho zara", read={"do": "unsure", "maybe": ["Maggi kitna hai", "Maggi ka rate"]})
    assert options_of(asked) == ["Maggi kitna hai", "Maggi ka rate"] and "1." in asked["answer"]
    assert "48" in words_of(talk(pick))


def test_nothing_understood_is_said_and_not_filled_with_a_table(talk):
    reply = talk("asdkjh qwe zxc", read={"do": "unsure"})
    assert reply["response_kind"] == "clarification" and "|" not in reply["answer"] and reply["suggestions"]


def test_the_same_is_not_said_the_same_way_three_times(talk):
    assert len({talk("asdkjh qwe zxc", read={"do": "unsure"})["answer"] for _ in range(4)}) > 1


# ---------------------------------------------------------------------------
# What the phone was not sure it heard
# ---------------------------------------------------------------------------


def test_the_other_things_it_may_have_heard_go_along(talk):
    reply = talk("ad to any mag", read={"do": "stock_in", "things": [{"name": MAGGI}]}, other_ways=["add 20 maggi", "at 20 maggi"])
    assert "add 20 maggi" in talk.asked[-1][1]
    assert on_card(reply) == (MAGGI, 20)


def test_two_different_numbers_heard_are_asked_about(talk):
    reply = talk("ad to any mag", read={"do": "stock_in", "things": [{"name": MAGGI}]}, other_ways=["add 20 maggi", "add 28 maggi"])
    assert reply["pending_action"] is None and "aggi" in words_of(reply)


# ---------------------------------------------------------------------------
# Remembering what was read, for the next person
# ---------------------------------------------------------------------------


def test_a_question_is_read_by_the_model_only_once(talk, grocery):
    line = "dukaan mein kaunsi cheez thodi si reh gayi"
    talk(line, read=look("low"))
    open_shop([product("Tea", 2)], shop="elsewhere")
    for shop in (grocery, "elsewhere"):
        asked = Talk(shop)
        assert asked(line)["answered_by"] == "deterministic" and not asked.asked


@pytest.mark.parametrize("line, form", [
    ("maal thoda sa bacha hai kya maggi ka", look("stock", MAGGI)), ("woh sab nikal do", {"do": "stock_out", "every": "all", "category": "Dairy", "amount": 5}),
    ("pichle 10 din mein kitna bika", {"do": "look", "about": "sales", "when": "last_days", "days": 10}), ("yeh kya hai bhai", {"do": "unsure"}),
], ids=["a name", "a change", "a number", "not understood"])
def test_what_is_only_true_here_and_now_is_not_kept(talk, grocery, line, form):
    talk(line, read=form)
    again = Talk(grocery)
    again(line, read=form)                              # fails if the model is not asked
    assert again.asked


def test_a_line_that_leans_on_the_one_before_is_not_kept(talk, grocery):
    talk("maggi kitna hai")
    talk("aur kya", read=look("low"))
    fresh = Talk(grocery)
    fresh("aur kya", read={"do": "unsure"})
    assert fresh.asked


def test_two_people_talking_at_once_do_not_mix(grocery):
    one, two = Talk(grocery), Talk(grocery)
    one.model(), two.model()

    async def both():
        facts = fact_store.get(grocery)
        return await asyncio.gather(nova.turn(one.line("20 maggi add karo"), facts), nova.turn(two.line("5 vim bar nikalo"), facts))

    a, b = asyncio.run(both())
    assert (on_card(a), on_card(b)) == ((MAGGI, 20), (VIM, -5))
    one("haan")
    assert (stock(grocery, "maggi"), stock(grocery, "vim")) == (68, 40)


def test_the_language_stays_with_a_short_answer():
    """"20" and "Tea" are in whatever was spoken before."""
    open_shop([product("Tea"), product("Salt")], customers=customers("Ravi"), invoices=[bill(sold("tea", 1, 10), days=1)], transactions=[moved("tea", 1, days=1)])
    english, hindi = Talk(), Talk()
    english("add salt", read={"do": "stock_in", "things": [{"name": "Salt"}]})
    hindi("salt add karna hai", read={"do": "stock_in", "things": [{"name": "Salt"}]})
    assert "Adding" in english("20")["answer"] and "add, total" in hindi("20")["answer"]
    assert stock(SHOP, "salt") == 20
