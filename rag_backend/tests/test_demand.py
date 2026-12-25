"""When to buy again, and how much: the same numbers as on the phone.

``demand_cases.json`` is read by ``test/services/demand_test.dart`` as well. After that, what the
record of stock moves means: a delivery is no sale, and an empty shelf is not a lack of buyers.
"""

import json
import os
import random

import demand
import pytest
from conftest import SHOP, Talk, ago, ist, moved, open_shop, product, words_of
from facts import fact_store

with open(os.path.join(os.path.dirname(__file__), "..", "demand_cases.json"), encoding="utf-8") as handle:
    SHARED = json.load(handle)


def judged(moves, on_hand, days_known=60, held=0, **how):
    sold, had = demand.days_of({ago_: (units, change) for ago_, units, change in moves}, on_hand, days_known)
    return demand.judge(sold, had, max(0, on_hand - held), **how)


@pytest.mark.parametrize("case", SHARED["cases"], ids=[c["name"] for c in SHARED["cases"]])
def test_the_same_as_on_the_phone(case):
    how = {k: case[k] for k in ("lead_days", "limit", "usual_limit", "on_the_way", "pack")}
    got, want = judged(case["moves"], case["on_hand"], case["days_known"], case["held"], **how), case["want"]
    assert got.per_day == pytest.approx(want["per_day"], abs=1e-5)
    assert (got.days_left, got.buy_at, got.buy_now, got.quantity) == (want["days_left"], want["buy_at"], want["buy_now"], want["quantity"])


def test_how_many_are_enough():
    assert SHARED["enough_for"]
    for mean, variance, share, units in SHARED["enough_for"]:
        assert demand.enough_for(mean, variance, share) == units, (mean, variance, share)


def test_an_order_is_never_none_and_never_wild():
    """Whatever the days looked like: what is bought is a whole number of packs, enough, and no year's worth."""
    luck = random.Random(5)
    for _ in range(600):
        days, pace, pack = luck.randint(0, 130), luck.choice([0, 0.1, 0.5, 2, 9, 80]), luck.choice([1, 1, 6, 12])
        moves = [(n, u, -u) for n in range(1, days) if (u := round(luck.expovariate(1 / pace)) if pace else 0)]
        left, coming = luck.randint(0, 300), luck.choice([0, 0, 40])
        got = judged(moves, left, days, lead_days=luck.randint(0, 9), limit=luck.choice([0, 3, 10, 25]), on_the_way=coming, pack=pack)
        assert got.per_day >= 0 and got.quantity >= 0 and got.quantity % pack == 0 and bool(got.quantity) is got.buy_now
        assert got.quantity <= 60 + pack + 40 * (got.per_day + 1) * 2, (got, pace)
        if got.buy_now:
            assert left + coming + got.quantity > got.buy_at, "or it is on the list again tomorrow"


# ---------------------------------------------------------------------------
# What the record of stock moves means
# ---------------------------------------------------------------------------


def tea(*moves, left=100, **more):
    """The product as Nova sees it, after these moves."""
    open_shop([product("Tea", left, **more)], transactions=list(moves), vendors=[{"id": "v", "name": "Mehta", "leadTimeDays": 9}])
    return fact_store.get(SHOP).products[0]


def every_day(units, first=1, last=60, **more):
    return [moved("tea", units, days=d, **more) for d in range(first, last + 1)]


def test_two_a_day_is_two_a_day():
    p = tea(*every_day(2))
    assert p.daily_burn_rate == pytest.approx(2) and p.days_of_supply == 50 and not p.needs_reorder


def test_half_a_day_does_not_look_like_a_slow_one():
    """Two were sold this morning so far. That is not a bad day, it is noon."""
    assert tea(*every_day(20), moved("tea", 2, days=0)).daily_burn_rate == pytest.approx(20)


def test_an_empty_shelf_is_not_a_lack_of_buyers():
    p = tea(*every_day(4, first=11, last=40), left=0)
    assert p.daily_burn_rate == pytest.approx(4) and p.needs_reorder and p.suggested_reorder_qty > 40


@pytest.mark.parametrize("kind", ["stock_in", "transfer", "adjustment", "damage", "hold", "release_hold", "sale_reversal"])
def test_only_what_was_sold_is_demand(kind):
    p = tea(*every_day(2), *[moved("tea", 50, days=d, kind=kind, quantityDelta=0) for d in (3, 9)])
    assert p.daily_burn_rate == pytest.approx(2) and p.units_out_window == 120


def test_boxes_that_became_pieces_were_not_sold():
    """Counted in boxes of 10 until five days ago: 3 boxes a day are 30 pieces a day."""
    p = tea(*every_day(30, last=4), moved("tea", 0, days=5, kind="unit_conversion", factor=10, quantityDelta=450), *every_day(3, first=6, last=30), left=500)
    assert p.daily_burn_rate == pytest.approx(30, rel=0.05)


def test_a_sale_late_at_night_belongs_to_that_day(clock):
    clock(ist(2026, 12, 25, 9))
    p = tea(moved("tea", 6, at=ist(2026, 12, 24, 23, 45)), moved("tea", 6, at=ist(2026, 12, 23, 0, 15)))
    assert p.days_since_last_sale == 1


def test_moves_from_tomorrow_and_from_long_ago_do_not_count():
    """A phone with the wrong date writes both."""
    p = tea(*every_day(2, last=120), moved("tea", 900, days=-3), moved("tea", 900, days=400))
    assert p.daily_burn_rate == pytest.approx(2) and p.units_out_window == 2 * 89


def test_a_slow_supplier_means_buying_sooner():
    quick, slow = tea(*every_day(5), left=45), tea(*every_day(5), left=45, vendor_id="v")
    assert slow.lead_time_days == 9 and slow.reorder_point > quick.reorder_point and slow.needs_reorder and not quick.needs_reorder


def test_the_limit_the_owner_chose_is_kept():
    """They want forty on the shelf, whatever sells."""
    assert tea(*every_day(1), left=35, min_threshold=40).needs_reorder and not tea(*every_day(1), left=35).needs_reorder


def test_what_has_not_sold_for_weeks_is_not_running_out():
    """Four mugs that nobody buys were on the list for ever, for being under the ten everything starts with."""
    open_shop([product("Mug", 4, min_threshold=10, created_at=ago(90)), product("Tea", 50)], transactions=[moved("tea", 2, days=d) for d in range(1, 60)])
    mug = fact_store.get(SHOP).products[0]
    assert not mug.needs_reorder and mug.days_of_supply > 900
    assert "Mug" not in words_of(Talk()("what should i order"))


def test_a_new_product_goes_by_its_limit_until_it_had_time_to_sell():
    open_shop([product("New Tea", 4, created_at=ago(3))], transactions=[moved("other", 1, days=d) for d in range(1, 60)])
    assert fact_store.get(SHOP).products[0].needs_reorder


def test_what_is_on_the_way_is_counted_once_it_is_ordered():
    order = {"id": "po", "status": "sent", "expectedDate": ago(-2), "items": [{"productId": "tea", "quantity": 80, "receivedQuantity": 30}]}
    open_shop([product("Tea", 5)], transactions=every_day(3), purchase_orders=[order])
    p = fact_store.get(SHOP).products[0]
    assert p.on_the_way == 50 and not p.needs_reorder
    for left_out in ({"status": "draft"}, {"status": "cancelled"}, {"status": "received"}, {"expectedDate": ago(demand.FORGOTTEN_ORDER_DAYS + 1)}):
        open_shop([product("Tea", 5)], transactions=every_day(3), purchase_orders=[{**order, **left_out}])
        p = fact_store.get(SHOP).products[0]
        assert p.on_the_way == 0 and p.needs_reorder, left_out


def test_what_is_promised_to_a_customer_is_not_there_to_sell():
    free, held = tea(*every_day(3), left=60), tea(*every_day(3), left=60, held_quantity=50)
    assert not free.needs_reorder and held.needs_reorder and held.available_qty == 10


def test_it_is_bought_by_the_box():
    p = tea(*every_day(3), left=2, pack_unit="box", units_per_pack=24)
    assert p.needs_reorder and p.suggested_reorder_qty % 24 == 0


def test_the_answer_goes_by_the_same_numbers():
    """The figure in the answer, the one on the card and the one on the "Buy again" page are one."""
    p = tea(*every_day(3), left=2)
    talk = Talk()
    assert f"Buy {p.suggested_reorder_qty} Tea" in words_of(talk("what should i order"))
    assert talk("yes")["pending_action"]["args"]["reorder_qty"] == p.suggested_reorder_qty
