"""Which of the two, and this week against last week.

Both are worked out by code. The model only reads what is to be compared, and is not
asked which is better.
"""

import pytest
from conftest import SHOP, Talk, bill, ist, moved, open_shop, product, sold, words_of

import reader
import sums
from asks import Ask
from facts import fact_store

WEDNESDAY = ist(2026, 12, 16)


def ask(about, when="", **more):
    return {"do": "look", "about": about, **({"when": when} if when else {}), **more}


def every_day(pid, units, days=40):
    return [moved(pid, units, days=d + 0.1) for d in range(days)]


@pytest.fixture
def two(clock):
    """Chips sell four a day and leave 2 rupees; oil sells one a day and leaves 20."""
    clock(WEDNESDAY)
    return open_shop([product("Chips", 100, price=10, cost=8), product("Oil", 100, price=140, cost=120), product("Soap", 50, price=40, cost=30)],
                     transactions=every_day("chips", 4) + every_day("oil", 1))


BOTH = [{"name": "Chips"}, {"name": "Oil"}]


def test_the_better_one_is_the_one_that_earns_more(two):
    reply = Talk()("what is the difference between chips and oil", read=ask("details", things=BOTH))
    assert "Oil earns you more: about ₹600 a month, against ₹240 for Chips. Chips sells more, but leaves less on each." in words_of(reply)
    card = reply["visual"]
    assert card["type"] == "comparison" and card["columns"] == ["Chips", "Oil"]
    rows = {r["label"]: (r["values"], r["best"]) for r in card["rows"]}
    assert rows["Sold in a month, about"] == ([120, 30], 0)
    assert rows["Earned on one"] == ([2, 20], 1)
    assert rows["Earned in a month, about"] == ([240, 600], 1)


def test_which_is_better_needs_no_second_opinion(two):
    talk = Talk()
    reply = talk("which is better chips or oil", read={"do": "advice", "about": "to_buy", "things": BOTH})
    assert words_of(reply).startswith("Oil earns you more")
    assert [purpose for purpose, _ in talk.asked] == ["reader"]


def test_without_a_buying_price_it_goes_by_what_sells(clock):
    clock(WEDNESDAY)
    open_shop([product("Chips", 100, price=10, cost=0), product("Oil", 100, price=140, cost=120)], transactions=every_day("chips", 4) + every_day("oil", 1))
    said = words_of(Talk()("compare chips and oil", read=ask("details", things=BOTH)))
    assert "Chips sells more: about 120 a month." in said and "can't compare the profit" in said


def test_two_that_do_not_sell(clock):
    clock(WEDNESDAY)
    open_shop([product("Chips", 100, price=10, cost=8), product("Oil", 100, price=140, cost=120), product("Soap", 50)], transactions=every_day("soap", 2))
    said = words_of(Talk()("compare chips and oil", read=ask("details", things=BOTH)))
    assert said.startswith("Chips and Oil are not selling now. On one piece Oil earns most: ₹20.")


def test_a_word_that_fits_several_is_not_one_side_of_it(clock):
    clock(WEDNESDAY)
    open_shop([product("Amul Milk"), product("Amul Butter"), product("Oil")])
    reply = Talk()("compare amul and oil", read=ask("details", things=[{"name": "amul"}, {"name": "Oil"}]))
    assert reply["visual"] is None and "Amul Milk" in reply["answer"] and "Amul Butter" in reply["answer"]


# ---------------------------------------------------------------------------
# Two times
# ---------------------------------------------------------------------------


@pytest.fixture
def december(clock):
    """1,000 on 5 November, 400 on 25 November, 600 on 10 December. It is 16 December."""
    clock(WEDNESDAY)
    return open_shop([product("Chips", 100, price=10, cost=6)], invoices=[
        bill(sold("chips", 100, 10, cost=6), at=ist(2026, 11, 5)), bill(sold("chips", 40, 10, cost=6), at=ist(2026, 11, 25)),
        bill(sold("chips", 60, 10, cost=6), at=ist(2026, 12, 10)),
    ])


def test_half_a_month_is_held_against_half_a_month(december):
    reply = Talk()("this month vs last month sales", read=[ask("sales", "this_month"), ask("sales", "last_month")])
    assert words_of(reply) == "Sales: this month ₹600, last month (November) ₹1,400. Last month (November) by this day: ₹1,000. So it is 40% less."
    rows = {r["label"]: r["values"] for r in reply["visual"]["rows"]}
    assert rows == {"Sales": [600, 1400], "Earned": [240, 560], "Pieces": [60, 140], "Bills": [1, 2]}
    assert reply["sections"] is None


def test_the_newer_time_comes_first_whichever_was_said_first(december):
    reply = Talk()("pichle mahine aur is mahine ki kamai", read=[ask("earned", "last_month"), ask("earned", "this_month")])
    assert reply["visual"]["columns"][0] in {"This month", "Is mahine"}
    assert reply["visual"]["columns"][1].startswith(("Last month", "Pichle mahine"))


def test_a_day_that_is_not_over_gets_no_percentage(clock):
    clock(WEDNESDAY)
    open_shop([product("Chips", 100)], invoices=[bill(sold("chips", 10, 10), days=1)])
    said = words_of(Talk()("today and yesterday sales", read=[ask("sales", "today"), ask("sales", "yesterday")]))
    assert said == "Sales: today ₹0, yesterday ₹100."


def test_both_times_are_counted_the_same_way(clock):
    """Last week had a bill, this week goods only left the shelf. Bills are held against bills."""
    clock(WEDNESDAY)
    facts = open_shop([product("Chips", 100, price=10)], invoices=[bill(sold("chips", 5, 10), days=8)], transactions=[moved("chips", 30, days=1), moved("chips", 20, days=9)])
    week, last = sums.days_for("this_week"), sums.days_for("last_week")
    assert sums.sales(facts, week).from_stock and not sums.sales(facts, last).from_stock
    now, then = sums.held(facts, [week, last])
    assert (now.total.paid, now.without_bill) == (0, 300) and (then.total.paid, then.without_bill) == (50, 200)
    said = words_of(Talk()("this week vs last week", read=[ask("sales", "this_week"), ask("sales", "last_week")]))
    assert "this week ₹0, last week ₹50" in said and "Goods that went without a bill: this week ₹300, last week ₹200." in said


def test_with_no_bills_at_all_both_go_by_the_shelf(clock):
    clock(WEDNESDAY)
    facts = open_shop([product("Chips", 100, price=10)], transactions=[moved("chips", 30, days=1), moved("chips", 20, days=9)])
    assert [s.total.paid for s in sums.held(facts, [sums.days_for("this_week"), sums.days_for("last_week")])] == [300, 200]


def test_the_figure_before_is_left_out_when_it_was_counted_in_another_way(clock):
    clock(WEDNESDAY)
    open_shop([product("Chips", 100, price=10)], invoices=[bill(sold("chips", 5, 10), days=8)], transactions=[moved("chips", 30, days=1)])
    said = words_of(Talk()("sales this week", maybe=ask("sales", "this_week")))
    assert "₹300" in said and "Before that" not in said


def test_whoever_may_not_see_bills_gets_neither(december):
    reply = Talk(can=["canViewProducts"])("this month vs last month sales", read=[ask("sales", "this_month"), ask("sales", "last_month")])
    assert "not allowed to see bills" in reply["answer"] and "600" not in reply["answer"]


@pytest.mark.parametrize("line, times", [
    ("aaj aur kal ki bikri", {"today", "yesterday"}),
    ("आज और कल की बिक्री", {"today", "yesterday"}),
    ("is hafte ki bikri pichhle hafte se zyada hai kya", {"this_week", "last_week"}),
    ("is mahine pichle mahine se zyada bika ya nahi", {"this_month", "last_month"}),
    ("did i sell more this year than last year", {"this_year", "last_year"}),
    ("kal aur parso kitna becha", {"yesterday", "day_before"}),
])
def test_two_times_in_one_line_are_two_even_if_the_model_kept_one(line, times):
    kept = reader._two_times(Ask(about="sales", when=sorted(times)[0]), line)
    assert {a.when for a in kept} == times and all(a.do == "look" for a in kept)


@pytest.mark.parametrize("line, when", [
    ("aaj kal kitna bik raha hai", "last_days"), ("aajkal bikri kaisi hai", "last_days"), ("aaj ki bikri", "today"),
    ("aaj ki nahi kal ki bikri batao", "yesterday"), ("bikri is hafte pichle hafte se kam kyun hai", "this_week"),
])
def test_one_time_stays_one(line, when):
    assert [a.when for a in reader._two_times(Ask(about="sales", when=when), line)] == [when]


def test_two_questions_stay_two(december):
    reply = Talk()("bikri is mahine aur sabse zyada kya bika pichle mahine", read=[ask("sales", "this_month"), ask("best_sellers", "last_month")])
    titles = [s["title"] for s in reply["sections"]]
    assert len(titles) == 2 and len(set(titles)) == 2 and all("mah" in t.lower() or "month" in t.lower() for t in titles)
    assert fact_store.get(SHOP).bills_loaded
