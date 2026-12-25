"""Whether a bill adds up, and what can be worked out when it does not.

Two mistakes would cost a shopkeeper money. A wrong number that looks sure, and
a right number that was "corrected". There are more tests for leaving things
alone than for changing them.
"""

import random

import pytest

from bill_sums import Bill, Row, check, compare, quality
from bill_units import name_of, pack_counts, same_size, unit_of


def row(name="Tea", qty=10, rate=20.0, amount=200.0, **more):
    return Row(name=name, qty=qty, rate=rate, amount=amount, **more)


def bill(*rows, total=None, **more):
    return check(Bill(rows=list(rows), total=total, **more))


def sure(one):
    return one.qty_sure and one.rate_sure


# --- What fits is sure --------------------------------------------------------


def test_rows_that_reach_the_total_are_sure():
    b = bill(row(), row("Salt", 5, 24.6, 123.0), total=323)
    assert b.adds_up is True and all(map(sure, b.rows)) and not b.trouble


def test_a_row_that_only_fits_itself_is_not_sure():
    # From a blurred photo a model reads the price and the amount wrong alike.
    b = bill(row(), row("Azithral", 10, 66.5, 665.0), total=1085)
    assert b.adds_up is False and not any(map(sure, b.rows))
    assert b.rows_total == 865 and b.should_be == 1085
    # Whoever reads it again is told that it does not fit, and not what would.
    assert b.trouble == ["The rows come to 865. That is not the total of the bill."]


def test_a_total_before_gst_that_the_model_made_up_proves_nothing():
    # It was the sum of its own wrong rows. The total at the end says otherwise.
    b = bill(row("Azithral", 10, 66.5, 665.0), taxable=665.0, gst=44.25, total=929)
    assert b.adds_up is False and not sure(b.rows[0])


def test_without_a_total_nothing_is_sure():
    b = bill(row())
    assert b.adds_up is None and not sure(b.rows[0]) and not b.trouble


def test_the_total_before_gst_will_do_when_there_is_no_other():
    assert bill(row(), taxable=200.0).adds_up is True


@pytest.mark.parametrize("amount, printed, fits", [
    (200.0, 199.6, True), (200.0, 200.4, True), (2000.0, 1999.0, True), (2000.0, 1998.0, False),
    (200.0, 201.0, False),                        # a rupee is much on a small bill
])
def test_rounding_of_the_total_is_no_mistake(amount, printed, fits):
    assert bill(row(rate=amount / 10, amount=amount), total=printed).adds_up is fits


def test_prices_rounded_to_the_paisa_still_fit():
    # 240 at 8.47: the true price was 8.4746.
    assert sure(bill(row(qty=240, rate=8.47, amount=2033.9), total=2034).rows[0])


def test_paise_left_out_by_hand_still_fit():
    assert sure(bill(row(qty=6, rate=52.71, amount=316), total=316).rows[0])


def test_a_few_paise_misread_change_nothing():
    b = bill(row(qty=24, rate=55.2, amount=1298.5, off=(2, None)), total=1298)
    assert sure(b.rows[0]) and b.rows[0].rate == 55.2


# --- The ways of writing a bill -------------------------------------------------


def test_discount_in_percent():
    b = bill(row(rate=100.0, amount=980.0, off=(2, None)), row("Salt"), total=1180)
    assert all(map(sure, b.rows))


def test_discount_in_rupees():
    b = bill(row(rate=100.0, amount=970.0, off=(30, None)), row("Salt", 5, 100.0, 485.0, off=(15, None)), total=1455)
    assert all(map(sure, b.rows))


def test_a_scheme_in_rupees_and_then_cash_discount_in_percent():
    b = bill(row(qty=60, rate=16.4, amount=944.94, off=(29.52, 1)), row("Marie", 12, 32.8, 389.66, off=(None, 1)), total=1335)
    assert all(map(sure, b.rows))


def test_a_discount_that_is_only_shown():
    # "Rate 98, Disc 2%": the 98 is what is left.
    b = bill(row(rate=98.0, amount=980.0, off=(2, None)), row("Salt", 5, 49.0, 245.0, off=(2, None)), total=1225)
    assert all(map(sure, b.rows))


def test_gst_in_the_amount():
    b = bill(row(rate=100.0, amount=1050.0, gst=5), row("Soap", 2, 100.0, 236.0, gst=18), gst=86.0, total=1286)
    assert all(map(sure, b.rows))
    assert b.rows[1].without_gst == pytest.approx(200) and b.rows[1].with_gst == pytest.approx(236)


def test_gst_under_the_rows():
    b = bill(row(rate=100.0, amount=1000.0, gst=5), gst=50.0, total=1050)
    assert b.rows[0].without_gst == 1000 and b.rows[0].with_gst == pytest.approx(1050)


def test_gst_under_the_rows_and_misread_there():
    # The percents of the rows still say what it must be.
    b = bill(row(rate=100.0, amount=1000.0, gst=5), row("Soap", 2, 100.0, 200.0, gst=18), gst=36.0, total=1286)
    assert b.adds_up is True


def test_gst_is_not_inside_because_a_small_bill_happens_to_fit():
    # 41 + 2.05 is 43.05. With 42 misread for 41, "GST inside" would be a rupee off as well.
    b = bill(row(qty=1, rate=42.0, amount=42.0, gst=5), gst=2.05, total=43)
    assert not (b.adds_up and b.rows[0].without_gst == pytest.approx(40))


def test_one_gst_rate_for_the_whole_bill():
    b = bill(row(rate=100.0, amount=1000.0), gst=50.0, total=1050)
    assert b.rows[0].with_gst == pytest.approx(1050)


def test_an_average_of_two_gst_rates_is_no_rate():
    b = bill(row(rate=100.0, amount=1000.0), row("Soap", 10, 100.0, 1000.0), gst=230.0, total=2230)
    assert b.adds_up is True and b.rows[0].without_gst == 1000 and b.rows[0].with_gst is None


def test_only_half_of_the_gst_printed_in_the_row():
    # A column "CGST %", and the same again as SGST.
    b = bill(row(rate=100.0, amount=1180.0, gst=9), gst=180.0, total=1180)
    assert sure(b.rows[0]) and b.rows[0].gst == 18 and b.rows[0].without_gst == pytest.approx(1000)


def test_gst_taken_out_of_the_price():
    b = bill(row(rate=105.0, amount=1000.0, gst=5), gst=50.0, total=1050)
    assert b.rows[0].without_gst == 1000 and b.rows[0].with_gst == pytest.approx(1050)


def test_gst_inside_but_nobody_says_how_much():
    b = bill(row(), total=200, inclusive=True)
    assert b.rows[0].with_gst == 200 and b.rows[0].without_gst is None


def test_a_bill_without_gst_has_one_price():
    b = bill(row(), total=200)
    assert b.rows[0].with_gst == b.rows[0].without_gst == 200


def test_freight_and_an_old_balance_beside_the_rows():
    assert bill(row(), total=350, other=150).adds_up is True


def test_a_discount_on_the_whole_bill_is_taken_off_every_row():
    b = bill(row(), row("Salt", 10, 80.0, 800.0), total=970, discount=30)
    assert b.rows[1].without_gst == pytest.approx(776)


def test_a_discount_the_rows_already_have_is_not_taken_off_twice():
    b = bill(row(rate=100.0, amount=980.0, off=(2, None)), total=980, discount=20)
    assert b.rows[0].without_gst == 980


def test_one_amount_copied_from_the_column_beside():
    # Every amount has GST in it, but for the one that was read from "Taxable".
    b = bill(row(rate=100.0, amount=1050.0, gst=5), row("Jam", 4, 50.0, 210.0, gst=5), row("Soap", 2, 100.0, 200.0, gst=5), gst=70.0, total=1470)
    assert b.adds_up is True and b.rows[2].amount == pytest.approx(210)


# --- Boxes and pieces -------------------------------------------------------------


def test_a_price_for_a_box():
    b = bill(row(qty=2, unit="BOX", pack="1x24", rate=182.4, amount=364.8), total=365)
    assert sure(b.rows[0]) and b.rows[0].pieces is None


def test_a_price_for_one_piece_in_a_box():
    b = bill(row(qty=2, unit="Cs", pack="72", rate=12.3, amount=1771.2), total=1771)
    assert sure(b.rows[0]) and b.rows[0].pieces == 144


def test_boxes_and_loose_pieces():
    b = bill(row(qty=1, unit="Cs", pack="48", loose=12, rate=24.9, amount=1494.0), total=1494)
    assert b.rows[0].pieces == 60


def test_the_column_with_all_the_pieces():
    b = bill(row(qty=4, unit="Box", loose=96, rate=7.6, amount=729.6), total=730)
    assert b.rows[0].pieces == 96


def test_how_many_are_in_a_box_told_only_by_the_amount():
    b = bill(row(qty=4, unit="Box", rate=7.6, amount=729.6), total=730)
    assert b.rows[0].pieces == 96 and b.rows[0].pieces_guessed


def test_a_printed_pack_is_not_overruled_by_a_number_that_happens_to_fit():
    b = bill(row(qty=2, unit="Cs", pack="72", rate=12.3, amount=1894.2), total=1894)
    assert b.rows[0].pieces is None and b.rows[0].note


def test_free_goods_counted_with_the_rest():
    b = bill(row(qty=12, free=2, rate=20.0, amount=200.0), total=200)
    assert b.rows[0].qty == 10 and not b.rows[0].qty_sure
    assert b.rows[0].note == "We took 10 as paid for, and 2 as free. Please check."


def test_a_free_row_costs_nothing():
    b = bill(row(), row("Tea free", 2, 0, 0), total=200)
    assert b.adds_up is True and b.rows[1].amount == 0 and sure(b.rows[1])


# --- What can be worked out ---------------------------------------------------------


def test_a_misread_quantity():
    b = bill(row(qty=16, rate=27.6, amount=276.0), row("Salt"), total=476)
    assert b.rows[0].qty == 10 and not b.rows[0].qty_sure and not b.rows[0].rate_sure
    assert b.rows[0].note == "We worked out 10 from the amount. Please check."
    assert b.adds_up is True and not b.trouble


def test_a_misread_price():
    b = bill(row(qty=12, rate=21.6, amount=331.2), row("Salt"), total=531)
    assert b.rows[0].rate == 27.6 and not b.rows[0].rate_sure


def test_a_misread_amount():
    b = bill(row(qty=12, rate=27.6, amount=381.2), row("Salt"), total=531)
    assert b.rows[0].amount == 331.2 and sure(b.rows[0]) and "fits the total" in b.rows[0].note


def test_two_rows_with_a_misread_amount():
    b = bill(row(qty=12, rate=27.6, amount=381.2), row("Salt", amount=900.0), row("Oil", 2, 120.0, 240.0), total=771)
    assert [r.amount for r in b.rows] == [331.2, 200.0, 240.0] and b.adds_up is True


def test_an_amount_that_is_not_printed():
    b = bill(row(amount=None), row("Salt"), total=400)
    assert b.rows[0].amount == 200 and sure(b.rows[0])


def test_a_price_that_is_not_printed_is_worked_out_but_not_sure():
    b = bill(row(rate=None), row("Salt"), total=400)
    assert b.rows[0].rate == 20 and b.rows[0].made == "rate" and not sure(b.rows[0])


def test_a_quantity_that_is_not_printed_is_worked_out_but_not_sure():
    b = bill(row(qty=None), row("Salt"), total=400)
    assert b.rows[0].qty == 10 and not b.rows[0].qty_sure


def test_rows_copied_twice_from_two_photos():
    b = bill(row(), row("Salt", 5, 24.6, 123.0), row("Salt", 5, 24.6, 123.0), total=323)
    assert len(b.rows) == 2 and b.adds_up is True


# --- What must be left alone -----------------------------------------------------------


def test_the_same_goods_twice_stay_twice_when_the_total_says_so():
    assert len(bill(row(), row(), total=400).rows) == 2


def test_two_ways_to_put_it_right_is_no_way():
    # 15 at 20, or 10 at 30: each is one figure away.
    b = bill(row(qty=10, rate=20.0, amount=300.0), total=300)
    assert (b.rows[0].qty, b.rows[0].rate) == (10, 20.0) and not sure(b.rows[0]) and b.trouble


def test_a_seller_who_cannot_multiply_is_quoted_not_corrected():
    b = bill(row("Lux", 12, 29.0, 368.0), row("Salt"), total=568)
    assert (b.rows[0].qty, b.rows[0].rate, b.rows[0].amount) == (12, 29.0, 368.0)
    assert not sure(b.rows[0]) and b.rows[0].note == "12 x 29 is 348, but the bill says 368."
    assert b.adds_up is True and sure(b.rows[1])


def test_nothing_is_corrected_without_a_total():
    b = bill(row(qty=16, rate=27.6, amount=276.0))
    assert b.rows[0].qty == 16 and not sure(b.rows[0])


def test_nothing_is_corrected_when_the_total_does_not_fit():
    b = bill(row(qty=16, rate=27.6, amount=276.0), row("Salt"), total=900)
    assert b.rows[0].qty == 16 and not any(map(sure, b.rows))


def test_a_quantity_is_not_corrected_to_a_part_of_one():
    b = bill(row(qty=3, rate=40.0, amount=100.0), row("Salt"), total=300)
    assert b.rows[0].qty == 3


def test_a_missing_row_is_told():
    b = bill(row(), total=520)
    assert b.adds_up is False and (b.rows_total, b.should_be) == (200, 520)


def test_many_wrong_rows_are_not_guessed_at():
    b = bill(*[row(f"Thing {n}", 10, 20.0, 170.0 + n) for n in range(12)], total=2400)
    assert b.adds_up is False and not any(map(sure, b.rows))


# --- Two readings of one bill -------------------------------------------------------------


def test_the_reading_that_adds_up_is_the_better_one():
    good, bad = bill(row(), total=200), bill(row(amount=260.0), total=200)
    assert quality(good) > quality(bad)
    assert quality(bill(row(), row("Salt"), total=520)) > quality(bill(row(amount=260.0), row("Salt"), total=520))


def test_a_storm_of_misread_figures():
    """A thousand bills, each with one figure misread. Hardly ever may a wrong number look sure."""
    rng, rows, sure_and_wrong = random.Random(5), 0, 0
    for _ in range(1000):
        truth = [(rng.choice([1, 2, 6, 10, 12, 24, 48]), round(rng.uniform(5, 500), 2), rng.choice([0, 5, 18])) for _ in range(rng.randint(3, 12))]
        goods = [Row(f"Thing {n}", qty=q, rate=r, gst=g, amount=round(q * r, 2)) for n, (q, r, g) in enumerate(truth)]
        gst = round(sum(q * r * g / 100 for q, r, g in truth), 2)
        total = round(sum(r.amount for r in goods) + gst)
        wrong, what = rng.choice(goods), rng.choice(["qty", "rate", "amount"])
        figures = list(f"{getattr(wrong, what):g}")
        at = rng.choice([i for i, c in enumerate(figures) if c != "."])
        figures[at] = rng.choice([c for c in "123456789" if c != figures[at]])
        setattr(wrong, what, float("".join(figures)))
        for r, (q, rate, _) in zip(check(Bill(rows=goods, gst=gst, total=total)).rows, truth):
            rows += 1
            sure_and_wrong += sure(r) and (r.qty != q or abs(r.without_gst - q * rate) > max(0.6, q * rate * 0.011))
    assert rows > 7000 and sure_and_wrong <= 3


def ten(**wrong):
    """Ten rows; [wrong] gives another price to some: b3=25 for the fourth."""
    return [row(f"Thing {n}", 10, float(wrong.get(f"b{n}", 20 + n)), 10.0 * wrong.get(f"b{n}", 20 + n)) for n in range(10)]


TEN = sum(10 * (20 + n) for n in range(10))


def test_where_two_readers_differ_on_one_row_that_is_the_wrong_one():
    one, two = bill(*ten(b3=66), total=TEN), bill(*ten(b3=68), total=TEN)
    assert [sure(r) for r in compare(one, two).rows] == [n != 3 for n in range(10)]


def test_two_readers_who_differ_on_much_are_both_guessing():
    one, two = bill(*ten(b3=66, b4=77, b5=88), total=TEN), bill(*ten(b3=68), total=TEN)
    assert not any(sure(r) for r in compare(one, two).rows)


def test_a_second_reading_that_puts_one_row_right_is_believed():
    one, two = bill(*ten(), total=TEN), bill(*ten(b3=66), total=TEN)
    assert all(sure(r) for r in compare(one, two).rows)


def test_a_second_reading_that_changed_much_to_make_it_fit_is_not():
    # -10, -40 and +50: the total is right and three rows are wrong.
    cooked, first = bill(*ten(b1=20, b2=18, b3=28), total=TEN), bill(*ten(b5=99), total=TEN)
    assert cooked.adds_up is True and all(map(sure, cooked.rows))
    after = compare(cooked, first)
    assert not any(map(sure, after.rows)) and after.unclear and after.adds_up is False


def test_one_row_of_the_other_reading_counts_once():
    one, two = bill(row(), row(), total=900), bill(row(), total=900)
    assert [sure(r) for r in compare(one, two).rows] == [True, False]


# --- Units, packs and sizes as bills write them ----------------------------------------------


@pytest.mark.parametrize("text, unit", [
    ("BXS.", "box"), ("पेटी", "box"), ("नग", "pcs"), ("Nos", "pcs"), ("K.G.", "kg"), ("DOZ", "dozen"), ("Cs", "case"),
    ("CRT", "crate"), ("PKT", "packet"), ("", ""), ("STR", "strip"), ("लीटर", "l"), ("thingies", "thingies"),
])
def test_units(text, unit):
    assert unit_of(text) == unit


@pytest.mark.parametrize("pack, name, counts", [
    ("1x24", "", (24,)), ("24's", "", (24,)), ("15'S", "", (15,)), ("60", "", (60,)), ("10x10", "", (10, 100)),
    ("100ML", "", ()), ("30 GM", "", ()), ("", "MAGGI 70GX48", (48,)), ("", "Tata namak 1 kg (25 pkt)", (25,)),
    ("", "मैगी मसाला 70 ग्राम (48 पैकेट)", (48,)), ("", "Parle-G 100g", ()), ("0", "", ()), ("100 ग्राम", "", ()),
    ("", "Dal (100 gram)", ()),
])
def test_how_many_are_in_a_box(pack, name, counts):
    assert pack_counts(pack, name) == counts


@pytest.mark.parametrize("printed, product, verdict", [
    ("PARLE G 100G", "Parle-G 200g", "other"), ("PARLE G 100GM", "Parle-G 100 g", "same"), ("SURF 1KG", "Surf 1000g", "same"),
    ("KURKURE 45G", "Kurkure 40g", "close"), ("DOLO 650MG", "Dolo 500 Tablet", "other"), ("DOLO 650MG", "Dolo 650 Tablet", "same"),
    ("GOODDY 75", "Good Day 75g", "same"), ("LED 9W", "LED Bulb 12W", "other"), ("KURKURE MM", "Kurkure 40g", ""),
    ("बिसलेरी 1 लीटर", "Bisleri 1L", "same"),
])
def test_sizes(printed, product, verdict):
    assert same_size(name_of(printed).sizes, name_of(product).sizes) == verdict


def test_a_price_tag_in_a_name_is_no_size():
    assert name_of("KURKURE MM 10/-") == (("kurkure", "mm"), frozenset(), 10.0)
    assert name_of("Parle G Rs.5").price == 5 and name_of("Parle G 10 wala").price == 10
    assert name_of("Dolo 650").price is None
