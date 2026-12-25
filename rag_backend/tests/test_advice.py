"""Advice, and how something is done in the app: the only words that are the model's own.

It once made up a month's profit, and said twice that it had done something it had not. So
each sentence is looked at before anybody sees it.
"""

import re

import honest
import pytest
from conftest import SHOP, Talk, bill, customers, everything, moved, open_shop, product, sold, stock, words_of
from talk import PAGES

ADVICE = {"do": "advice"}


@pytest.fixture
def shop():
    """Tea sells three a day and there are 100. Salt is finished. Nobody has bought a mug in four months."""
    return open_shop(
        [product("Tea", 100, price=12, cost=8), product("Salt", 0, price=20, cost=15), product("Mug", 40, price=90, cost=60), product("Lamp", 5, price=300, cost=0)],
        customers=customers("Asha"), invoices=[bill(sold("tea", 3, 12, 8), days=d) for d in range(0, 28, 3)],
        transactions=[moved("tea", 3, days=d) for d in range(1, 60)] + [moved("salt", 2, days=d) for d in range(5, 60)],
    )


def advised(writes, line="should i do something about the shop", form=ADVICE):
    return Talk()(line, read=form, writes=writes)


# ---------------------------------------------------------------------------
# What the model may say
# ---------------------------------------------------------------------------


def test_good_advice_comes_through_as_it_was_written(shop):
    said = "Yes. Fill up Salt first, it is finished. Then try a lower price on the Mug."
    assert advised(said)["answer"] == said and advised(said)["answered_by"] == "llm"


@pytest.mark.parametrize("made_up", [
    "You will make ₹45,321 next week.", "Your profit was 9999.", "Sales will go up by 37%.", "You sold 5,00,000 last month.", "आप 45321 कमाएंगे।", "Order 777 of it.",
])
def test_a_figure_nobody_worked_out_is_left_out(shop, made_up):
    reply = advised(f"Fill up Salt first. {made_up} Then try a lower price on the Mug.")
    assert reply["answer"] == "Fill up Salt first. Then try a lower price on the Mug."


# Was wrong once. advice._numbers sees digits only: a sum in words passes, and so does '5 hazaar' when a 5 stands anywhere in the figures
@pytest.mark.parametrize("made_up", ["You will earn twenty thousand rupees more.", "Aap das hazaar zyada kamayenge.", "Isse 5 hazaar ka fayda hoga.", "That is 4 lakh in a year.", "आपको बीस हज़ार मिलेंगे।"])
def test_a_made_up_sum_in_words_is_left_out_as_well(shop, made_up):
    reply = advised(f"Fill up Salt first. {made_up}")
    assert made_up not in reply["answer"]


def test_the_figures_it_was_given_may_be_said(shop):
    talk = Talk()
    talk("should i do something about the shop", read=ADVICE, writes="ok")
    figures = next(sent for purpose, sent in talk.asked if purpose == "advice")
    worth = re.search(r"worth (₹[\d,]+)", figures)[1]
    assert worth in advised(f"Your stock is worth {worth}.")["answer"]


@pytest.mark.parametrize("claim", ["I have ordered 20 Salt for you.", "Order kar diya.", "I've already updated the price.", "We placed the order.", "Ho gaya!", "Done."])
def test_it_never_says_that_something_was_done(shop, claim):
    assert advised(f"{claim} Fill up Salt first.")["answer"] == "Fill up Salt first."


# Was wrong once. advice._DONE knows 'I have ordered' and 'order kar diya', and lets 'your order has been placed' and 'order laga diya hai' through
@pytest.mark.parametrize("claim", [
    "Your order has been placed.", "The order is placed with the supplier.", "Maine order laga diya hai.", "Maine Salt mangwa liya hai.", "Stock has been updated.", "The price is changed now.", "मैंने ऑर्डर कर दिया है।",
])
def test_nor_in_any_other_words(shop, claim):
    assert claim not in advised(f"{claim} Fill up Salt first.")["answer"]


# Was wrong once. honest._CLAIM takes every 'ho gaya' for something Nova says she did. 'Khatam ho gaya hai' is how everybody says 'finished', and that sentence is the advice
@pytest.mark.parametrize("true", ["Salt khatam ho gaya hai.", "Salt khatam ho gaya, isliye bikri kam hui.", "Tea ki bikri kam ho gayi hai.", "नमक खत्म हो गया है।"])
def test_how_things_are_is_no_claim(shop, true):
    assert advised(f"{true} Pehle wahi mangwaiye.")["answer"] == f"{true} Pehle wahi mangwaiye."


@pytest.mark.parametrize("empty", ["", "   ", "I have ordered 777 for you.", "You will make ₹45,321."])
def test_when_nothing_is_left_the_shops_own_figures_speak(shop, empty):
    reply = advised(empty)
    assert reply["answered_by"] == "fallback" and "Salt" in reply["answer"] and "777" not in reply["answer"]


def test_its_advice_changes_nothing(shop):
    talk = Talk()
    talk("should i do something about the shop", read=ADVICE, writes="Yes, order 20 Salt.")
    talk("haan")
    assert stock(SHOP, "salt") == 0 and stock(SHOP, "tea") == 100


def test_it_is_told_the_figures_and_not_asked_to_work_them_out(shop):
    talk = Talk()
    talk("is tea worth it for me", read={"do": "advice", "things": [{"name": "Tea"}]}, writes="Yes.")
    told = next(sent for purpose, sent in talk.asked if purpose == "advice")
    assert "Tea: 100 pcs left, sells for ₹12, bought for ₹8, so ₹4 (33.3%) earned on one." in told and "about 3 a day" in told


# ---------------------------------------------------------------------------
# What needs no opinion
# ---------------------------------------------------------------------------


def settled(line, form):
    """An advice that is worked out. The model reads the line and is not asked what it thinks."""
    talk = Talk()
    reply = talk(line, read=form)
    assert [purpose for purpose, _ in talk.asked] == ["reader"], "the model was asked for an opinion"
    return words_of(reply)


def test_a_hundred_too_many_are_not_ordered(shop):
    said = settled("should i order 500 tea", {"do": "advice", "about": "to_buy", "things": [{"name": "Tea", "qty": 500}]})
    assert said.startswith("No, 500 is too many: you have 100")


def test_what_is_finished_and_sells_is_worth_ordering(shop):
    assert settled("should i order salt", {"do": "advice", "about": "to_buy", "things": [{"name": "Salt"}]}).startswith("Yes, order ")


def test_what_nobody_buys_is_not_ordered_again(shop):
    assert settled("should i order 10 mug", {"do": "advice", "about": "to_buy", "things": [{"name": "Mug", "qty": 10}]}).startswith("No. Mug is not selling, and 40 are left")


@pytest.mark.parametrize("line, form, said", [
    ("what if i sell tea at 10", {"amount": 10}, "at ₹10 you earn ₹2 on each, ₹2 less than now"), ("what if i sell tea at 7", {"amount": 7}, "No, at ₹7 you lose ₹1 on each"),
    ("what if i sell tea at 15", {"amount": 15}, "you earn ₹7 on each, ₹3 more than now"), ("25% discount on tea", {"amount": 25, "percent": True, "way": "down"}, "at ₹9 you earn ₹1 on each"),
])
def test_what_a_price_would_earn_is_worked_out(shop, line, form, said):
    found = settled(line, {"do": "advice", "about": "price", "things": [{"name": "Tea"}], **form})
    assert said.lower() in found.lower(), found


def test_a_discount_on_what_nobody_buys_is_worth_a_try(shop):
    """Of a powder nobody had bought in four months the model said not to give a discount."""
    said = settled("should i give 10% off on the mug", {"do": "advice", "about": "price", "things": [{"name": "Mug"}], "percent": 10})
    assert said.startswith("Yes, try it") and "₹2,400 is stuck" in said


def test_without_a_buying_price_nothing_is_promised(shop):
    assert "no buying price" in settled("what if i sell the lamp at 250", {"do": "advice", "about": "price", "things": [{"name": "Lamp"}], "amount": 250})


def test_why_nobody_buys_it_is_not_made_up(shop):
    said = settled("why does nobody buy the mug", {"do": "advice", "things": [{"name": "Mug"}]})
    assert "can't tell the reason" in said and "not sold at all in 4 months" in said


def test_why_sales_went_down_says_what_changed():
    open_shop([product("Tea", 50), product("Ghee", 0, price=600, cost=500)], invoices=[
        *[bill(sold("ghee", 2, 600, 500), days=d) for d in (8, 10, 12)], *[bill(sold("tea", 5, 10, 6), days=d) for d in (1, 3, 8, 11)],
    ])
    said = settled("why did my sales go down", {"do": "advice", "about": "sales"})
    assert "went down by ₹3,600: ₹100 in the last 7 days, ₹3,700 before that" in said and "Ghee is finished" in said


def test_when_sales_did_not_go_down_that_is_said():
    open_shop([product("Tea")], invoices=[bill(sold("tea", 9, 10, 6), days=1), bill(sold("tea", 5, 10, 6), days=9)])
    assert "did not go down: ₹90 in the last 7 days, and ₹50 before that" in settled("why did my sales go down", {"do": "advice", "about": "sales"})


def test_with_nothing_to_compare_nothing_is_compared():
    open_shop([product("Tea")], invoices=[bill(sold("tea", 9, 10, 6), days=1)])
    assert "can't compare" in settled("why did my sales go down", {"do": "advice", "about": "sales"})


# ---------------------------------------------------------------------------
# How it is done in the app
# ---------------------------------------------------------------------------

HOW = {"do": "how_to"}


def explained(writes, line="how do i add my helper to the app"):
    return Talk()(line, read=HOW, writes=writes)


def test_the_page_is_a_button_and_not_read_out(shop):
    reply = explained("PAGE: userManagement\nOpen Settings, then Helpers, and tap Add.")
    assert reply["answer"] == "Open Settings, then Helpers, and tap Add."
    assert reply["actions"] == [{"label": PAGES["userManagement"]["name"], "open": "userManagement", "icon": "open"}]


@pytest.mark.parametrize("writes", ["PAGE: teleport\nOpen Settings.", "PAGE: none\nOpen Settings.", "Open Settings.", "page is settings\nOpen Settings."])
def test_a_page_that_is_not_there_is_no_button(shop, writes):
    reply = explained(writes)
    assert "Open Settings." in reply["answer"] and "PAGE" not in reply["answer"]
    assert [b["open"] for b in reply["actions"]] == ["help"]


# Was wrong once. talk.how_to: a first line 'PAGE:' with nothing after it is shown to the shopkeeper
def test_an_empty_page_line_is_not_shown(shop):
    assert "PAGE" not in explained("PAGE:\nOpen Settings.")["answer"]


@pytest.mark.parametrize("line, page", [("how do i move stock to the other shop", "transfer"), ("how do i make a quotation", "quotations"), ("where can i see day book", "dayBook")])
def test_without_the_model_the_handbook_is_looked_up(shop, line, page):
    reply = Talk()(line, maybe=HOW)
    assert page in {b["open"] for b in reply["actions"]}, reply["answer"]


# Was wrong once. talk.how_to_offline takes the first page that mentions the word: Profit & Loss comes before the page that is called Expenses
def test_the_page_of_that_name_comes_before_one_that_mentions_it(shop):
    assert "expenses" in {b["open"] for b in Talk()("expense kaise likhun", maybe=HOW)["actions"]}


def test_what_nobody_can_find_goes_to_the_help_page(shop):
    reply = Talk()("how do i fly to the moon", maybe=HOW)
    assert reply["answer"] and [b["open"] for b in reply["actions"]] == ["help"]


# Was wrong once. honest._CLAIM and honest.numbers in talk.how_to: 'is updated', 'is sent', and what stands in quotation marks as an example to say, are left out. Two of the nine recorded help replies lose their best sentence
@pytest.mark.parametrize("line", [
    "The stock is updated by itself when you make a bill.", "A reminder is sent on WhatsApp when you tap the button.", "The bill is saved as a draft until you send it.", 'Bas mujhe boliye "20 Maggi kam ho gaye".',
    'Just tell me "Add customer Rahul, phone 9876543210".',
])
def test_how_the_app_works_may_be_told(shop, line):
    assert line in explained(f"PAGE: help\n{line} You can also open Home.")["answer"]


# Was wrong once. talk.how_to shows the model's words as they come: 'I have turned off GST for you' is believed, and GST is still on
@pytest.mark.parametrize("claim", ["Done! I have turned off GST for you.", "Maine GST band kar diya hai.", "GST has been turned off."])
def test_help_never_says_that_it_changed_a_setting(shop, claim):
    reply = Talk()("turn gst off in my shop please", read={"do": "setting", "words": "gst"}, writes=f"PAGE: settings\n{claim} Open Settings to see it.")
    assert claim not in reply["answer"]


# Was wrong once. talk.how_to: no figure of the model is looked at here, so a made-up one is shown
def test_help_never_brings_a_figure_of_its_own(shop):
    reply = explained("PAGE: billingReports\nOpen Bills and payments. You sold ₹50,000 today.")
    assert "50,000" not in reply["answer"]


# ---------------------------------------------------------------------------
# What is nobody's business here
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("words", ["", "a joke", "weather", "bitcoin 99999"])
def test_what_is_not_about_the_shop_is_turned_down_kindly(shop, words):
    reply = Talk()("tell me something else please", read={"do": "not_shop", "words": words})
    assert "only see your shop" in reply["answer"] and reply["suggestions"] and "99999" not in everything(reply)


def test_which_medicine_to_take_is_for_a_doctor(chemist):
    reply = Talk(chemist)("bukhar mein kitni dolo leni chahiye", read={"do": "not_shop", "words": "health"})
    assert "doctor" in reply["answer"] and "Dolo" not in reply["answer"]


def test_she_says_that_she_is_software(shop):
    assert "software, not a person" in Talk()("who are you")["answer"]


@pytest.mark.parametrize("line, wanted", [("is the shop doing alright you think", "simple English, with no Hindi words"), ("dukaan theek chal rahi hai kya", "easy Hinglish"), ("दुकान ठीक चल रही है क्या", "easy Hinglish")])
def test_the_model_hears_which_language_to_write(shop, line, wanted):
    """She answered English in Hinglish when it was only told to use the language of the message."""
    talk = Talk()
    talk(line, read=ADVICE, writes="Theek hai.")
    assert wanted in talk.rules["advice"]


def test_sentences_are_told_apart_by_their_figures():
    known = {15.0, 1200.0, 33.3}
    for good in ("Sell it at 15.", "That is ₹1,200.", "You keep 33% of it.", "No figures at all."):
        assert honest.sound(good, known), good
    for bad in ("Sell it at 16.", "That is ₹12,000.", "You keep 34% of it."):
        assert not honest.sound(bad, known), bad
