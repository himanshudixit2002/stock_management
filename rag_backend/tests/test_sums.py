"""The figures, worked out here by hand or by other code, and held against Nova's.

The rules are those of the app's Reports page: ``test/services/shop_report_test.dart`` has
the same examples under nearly the same names. Two answers to "how much did I earn" in one
app are worse than none.
"""

import random
import re
from datetime import date, timedelta

import facts as fact_layer
import pytest
import sums
from conftest import SHOP, Talk, bill, customers, ist, moved, open_shop, product, sold, words_of
from evals import medical

TEA = [product("Tea", 50, price=10, cost=8.5)]


def total(name="last_days", count=30, per="", **only):
    from facts import fact_store

    return sums.sales(fact_store.get(SHOP), sums.days_for(name, count), sums.Only(**only), per)


def amounts(reply):
    """Every amount of money in the first sentences, as numbers."""
    return [float(a.replace(",", "")) for a in re.findall(r"₹([\d,]+(?:\.\d+)?)", words_of(reply))]


# ---------------------------------------------------------------------------
# Against figures somebody else worked out
# ---------------------------------------------------------------------------


def test_the_chemists_figures_are_the_ones_worked_out_by_itself(chemist):
    truth, talk = medical.truth(), Talk(chemist)
    assert amounts(talk("aaj ki bikri"))[0] == truth["today"]
    assert amounts(talk("kal ki bikri"))[0] == truth["yesterday"]
    assert amounts(talk("aaj ka profit"))[0] == truth["profit_today"]
    assert amounts(talk("kal ka profit"))[0] == truth["profit_yesterday"]
    assert amounts(talk("who owes me money"))[0] == truth["owed"]
    assert amounts(talk("what is my stock worth"))[0] == truth["worth_selling"]
    for days, sales, earned in ((7, "last_7_days", None), (30, "last_30_days", "profit_last_30_days")):
        look = {"do": "look", "when": "last_days", "days": days}
        assert amounts(talk(f"{days} din ka batao zara", maybe={**look, "about": "sales"}))[0] == truth[sales]
        if earned:
            assert amounts(talk(f"{days} din ki kamai batao zara", maybe={**look, "about": "earned"}))[0] == truth[earned]
    assert amounts(talk("kharid ke hisaab se maal", maybe={"do": "look", "about": "worth", "buying": True}))[0] == truth["worth_buying"]


def test_what_each_customer_of_the_chemist_owes(chemist):
    for name, amount in medical.truth()["owes"].items():
        assert amounts(Talk(chemist)(f"{name} ka udhaar"))[0] == amount
    assert "kuch lena baaki nahi" in words_of(Talk(chemist)("ramesh patil ka udhaar"))


def test_how_many_of_each_product_the_chemist_sold(chemist):
    for name, units in medical.truth()["sold_30_days"].items():
        form = {"do": "look", "about": "sales", "things": [{"name": name}], "when": "last_days", "days": 30}
        said = words_of(Talk(chemist)(f"{name} mahine bhar mein kitna gaya", maybe=form))
        assert f" {units} " in said.replace("ke ", " ").replace("  ", " ") if units else "nahi bika" in said, said


# ---------------------------------------------------------------------------
# Bills: tax, discounts, returns
# ---------------------------------------------------------------------------


def test_it_adds_up_to_what_was_billed_however_it_is_looked_at():
    """Two hundred bills with tax inside, discounts on lines and on the whole."""
    luck, bills, paid, net, cost = random.Random(7), [], 0.0, 0.0, 0.0
    for n in range(200):
        off = 5.0 if luck.randrange(5) == 0 else 0.0
        lines = [sold(p, 1 + luck.randrange(4), 10.0 + luck.randrange(90), 5.0 + luck.randrange(20), tax=luck.choice([0, 5, 18]), off=10 if luck.randrange(6) == 0 else 0) for p in ("tea", "milk")]
        whole = sum(ln["quantity"] * ln["unitPrice"] * (1 - ln["discountPercent"] / 100) for ln in lines)
        tax = 0.0
        for ln in lines:
            part = ln["quantity"] * ln["unitPrice"] * (1 - ln["discountPercent"] / 100) * (whole - off) / whole
            before = part / (1 + ln["taxRate"] / 100)
            tax, net, cost = tax + part - before, net + before, cost + ln["quantity"] * ln["unitCostAtSale"]
        paid += whole - off
        bills.append(bill(*lines, days=luck.randrange(7), off=off, tax=tax, to=f"C{luck.randrange(3)}" if luck.random() < 0.5 else ""))
    open_shop([product("Tea", category="Drinks"), product("Milk", category="Dairy")], invoices=bills)
    for per in ("", "product", "category", "customer", "day", "weekday", "month", "brand", "supplier"):
        found = total(count=7, per=per)
        assert found.total.paid == pytest.approx(paid) and found.total.profit == pytest.approx(net - cost) and found.total.bills == 200, per
        if per:
            assert sum(r.paid for r in found.rows) == pytest.approx(paid) and sum(r.profit for r in found.rows) == pytest.approx(net - cost), per


def test_gst_comes_out_of_both_prices_once_the_shop_says_it_is_in_both():
    """The biscuit: bought at 8.50 and sold at 10, 18% inside both. Earned, and not lost."""
    bills = [bill(sold("tea", 100, 10, 8.5, tax=18), tax=1000 - 1000 / 1.18)]
    open_shop(TEA, invoices=bills)
    assert total().total.profit == pytest.approx(1000 / 1.18 - 850)
    open_shop(TEA, invoices=bills, company={"settings": {"billing": {"costIncludesTax": True}}})
    assert total().total.profit == pytest.approx(150 / 1.18)
    # A bill without tax gives nothing back for the tax that was paid.
    open_shop(TEA, invoices=[bill(sold("tea", 100, 10, 8.5))], company={"settings": {"billing": {"costIncludesTax": True}}})
    assert total().total.profit == pytest.approx(150)


def test_tax_on_top_is_paid_by_the_customer_and_earned_by_nobody():
    open_shop(TEA, invoices=[bill(sold("tea", 10, 100, 60, tax=18), inclusive=False, tax=180)])
    found = total(per="product")
    assert (found.total.paid, found.total.profit, found.rows[0].paid) == (1180, 400, 1180)


def test_an_old_bill_with_rates_and_no_tax_was_made_with_tax_off():
    old = bill(sold("tea", 1, 118, 60, tax=18), tax=0)
    old.pop("taxEnabled")
    open_shop(TEA, invoices=[old])
    assert total().total.profit == 58
    open_shop(TEA, invoices=[bill(sold("tea", 1, 118, 60, tax=18), tax=18, taxEnabled=False)])
    assert total().total.profit == 58


def test_goods_that_came_back_take_back_the_sale_and_the_profit():
    first = bill(sold("tea", 3, 10, 8.5, tax=18), tax=30 - 30 / 1.18, to="Asha")
    back = bill(sold("tea", 1, 10, 8.5, tax=18), tax=10 - 10 / 1.18, invoiceType="creditNote", linkedSalesOrderId=first["id"])
    open_shop(TEA, invoices=[first, back], company={"settings": {"billing": {"costIncludesTax": True}}})
    found = total(per="product")
    assert (found.total.paid, found.total.bills, found.rows[0].units) == (20, 1, 2)
    assert found.total.profit == pytest.approx(2 * 1.5 / 1.18)
    # It was Asha who brought it back, though the note does not say so.
    assert [(r.name, r.units) for r in total(per="customer").rows] == [("Asha", 2)]


def test_a_return_that_does_not_write_its_tax_uses_that_of_the_bill():
    first = bill(sold("tea", 1, 10, 8.5, tax=18), tax=10 - 10 / 1.18)
    back = bill(sold("tea", 1, 10, 8.5), inclusive=False, invoiceType="creditNote", linkedSalesOrderId=first["id"])
    open_shop(TEA, invoices=[first, back], company={"settings": {"billing": {"costIncludesTax": True}}})
    assert total().total.paid == pytest.approx(0) and total().total.profit == pytest.approx(0)


def test_money_given_back_without_goods_comes_off():
    first = bill(sold("tea", 10, 10, 6))
    open_shop(TEA, invoices=[first, bill(invoiceType="creditNote", linkedSalesOrderId=first["id"], total=15, subtotal=15)])
    assert (total().total.paid, total().total.profit, total().total.units) == (85, 25, 10)


def test_drafts_cancelled_bills_and_what_is_no_bill_are_no_sales():
    others = [bill(sold("tea", 9, 10, 6), status=s) for s in ("draft", "cancelled")] + [bill(sold("tea", 9, 10, 6), invoiceType=t) for t in ("purchase", "proforma", "deliveryChallan", "debitNote")]
    open_shop(TEA, invoices=[bill(sold("tea", 1, 10, 6)), *others])
    found = total(per="product")
    assert (found.total.paid, found.total.bills, found.total.units, sum(found.received.values())) == (10, 1, 1, 10)


# Was wrong once. facts._cost keeps a cost of 0, and the app writes 0 for a product without a buying price: Nova calls the whole sale profit
def test_a_missing_buying_price_is_said_and_never_taken_for_a_big_profit():
    """The app freezes the product's costPrice on the bill, and that is 0 until somebody fills it in."""
    open_shop([product("Tea", cost=0, price=100)], invoices=[bill(sold("tea", 5, 100, 0))])
    said = words_of(Talk()("how much did i earn today"))
    assert "buying price" in said


def test_a_bill_from_before_costs_were_kept_is_left_out_of_the_profit_and_that_is_said():
    open_shop(TEA, invoices=[bill(sold("tea", 5, 100), sold("tea", 1, 10, 6))])
    said = words_of(Talk()("how much did i earn today"))
    assert "₹4 " in said and "no buying price" in said


# ---------------------------------------------------------------------------
# Goods that went without a bill
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("number, reason", [
    ("INV-1", "INV #INV-1"), ("INV-0007", "INV #INV-0007: kept-aside stock used"), ("SK 26-0001", "INV #SK 26-0001"), ("inv-9", "Inv # INV-9."), ("INV-3", "Cancelled INV #INV-3"),
])
def test_stock_that_left_with_a_bill_is_not_counted_twice(number, reason):
    open_shop([*TEA, product("Milk", price=20)], invoices=[bill(sold("tea", 5, 10, 6), invoiceNumber=number)],
              transactions=[moved("tea", 5, reason=reason), moved("milk", 3, reason="Home", unitCostAtSale=12)])
    found = total(per="product")
    assert (found.total.paid, found.without_bill, {r.name: r.units for r in found.rows}) == (50, 60, {"Tea": 5, "Milk": 3})
    said = words_of(Talk()("sales today"))
    assert "₹50 " in said and "₹60 more went out without a bill" in said


def test_a_shop_that_makes_no_bills_still_sees_what_it_sold():
    open_shop(TEA, transactions=[moved("tea", 4, unitCostAtSale=8.5), moved("tea", 2, days=1, unitCostAtSale=8.5)])
    said = words_of(Talk()("sales today"))
    assert "₹40" in said and "no bills" in said
    assert total("today").total.profit == 6


# Was wrong once. sums.sales leaves goods without a bill out of the profit; the app's 'You earned' (ShopReport.grossProfit) counts them, so the two differ
def test_the_profit_is_the_one_on_the_reports_page():
    """shop_report.dart: revenue, cost and profit also count goods that went out without a bill."""
    open_shop(TEA, invoices=[bill(sold("tea", 2, 10, 8.5))], transactions=[moved("tea", 4, reason="Gift", unitCostAtSale=8.5)])
    assert total().total.profit == pytest.approx(2 * 1.5 + 4 * 1.5)


def test_what_was_done_by_mistake_and_taken_back_was_never_sold():
    """Undoing a wrong "add 11" used to read as eleven sold."""
    open_shop(TEA, transactions=[
        moved("tea", 11, days=1.02, kind="stock_in"), moved("tea", 11, days=1.01, reason="Undo stock-in"),
        moved("tea", 7, days=2.02), moved("tea", 7, days=2.01, kind="stock_in", reason="Undo"), moved("tea", 3, days=3),
    ])
    found = total(per="product")
    assert (found.total.units, [r.units for r in sums.came_in(fact_layer.fact_store.get(SHOP), sums.days_for("last_days", 30))]) == (3, [])


def test_only_the_move_that_was_undone_is_forgotten():
    """The same count, a day earlier or on another shelf, was meant."""
    open_shop(TEA, transactions=[
        moved("tea", 5, days=1), moved("tea", 5, days=0.02, location="Shop"), moved("tea", 5, days=0.01, kind="stock_in", reason="Undo", location="Godown"),
        moved("tea", 5, days=0, kind="stock_in", reason="Undo", location="Shop"),
    ])
    assert total(per="product").total.units == 5


def test_damage_counts_and_moves_are_not_sales():
    open_shop(TEA, transactions=[moved("tea", 9, kind=k, quantityDelta=-9) for k in ("damage", "adjustment", "transfer", "hold", "unit_conversion")])
    assert total(per="product").rows == []


# ---------------------------------------------------------------------------
# Days, as the calendar on an Indian wall has them
# ---------------------------------------------------------------------------


def test_the_day_begins_at_midnight_in_india(clock):
    """At half past midnight it is still yesterday in London."""
    clock(ist(2027, 1, 5, 0, 30))
    open_shop(TEA, invoices=[bill(sold("tea", 1, amount), at=when) for amount, when in (
        (100, ist(2027, 1, 5, 0, 10)), (900, ist(2027, 1, 4, 23, 50)), (50, ist(2027, 1, 4, 0, 0)), (7000, ist(2027, 1, 3, 23, 59)))])
    talk = Talk()
    assert amounts(talk("sales today")) == [100, 950]
    assert amounts(talk("sales yesterday")) == [950, 7000]
    # 5 January 2027 is a Tuesday.
    assert amounts(talk("sales this week"))[0] == 1050 and amounts(talk("sales this month"))[0] == 8050


def test_dates_may_be_saved_in_any_shape(clock):
    """A Timestamp, a text with or without a zone, seconds, milliseconds: all the same afternoon."""
    clock(ist(2027, 1, 5, 20))
    noon = ist(2027, 1, 5)
    shapes = [noon, noon.isoformat(), noon.isoformat().replace("+00:00", "Z"), noon.replace(tzinfo=None).isoformat(), noon.timestamp(), int(noon.timestamp() * 1000)]
    open_shop(TEA, invoices=[bill(sold("tea", 1, 10), at=noon, invoiceDate=shape) for shape in shapes] + [bill(sold("tea", 1, 999), invoiceDate=odd) for odd in (None, "", "yesterday", True)])
    assert amounts(Talk()("sales today"))[0] == 60


@pytest.mark.parametrize("name, start, end", [
    ("today", (2026, 12, 24), (2026, 12, 24)), ("yesterday", (2026, 12, 23), (2026, 12, 23)), ("day_before", (2026, 12, 22), (2026, 12, 22)), ("this_week", (2026, 12, 21), (2026, 12, 24)),
    ("last_week", (2026, 12, 14), (2026, 12, 20)), ("this_month", (2026, 12, 1), (2026, 12, 24)), ("last_month", (2026, 11, 1), (2026, 11, 30)),
])
def test_the_days_a_word_stands_for(name, start, end):
    found = sums.days_for(name, today=date(2026, 12, 24))
    assert (found.start, found.end) == (date(*start), date(*end))


def test_last_month_in_january_is_december_of_last_year():
    found = sums.days_for("last_month", today=date(2027, 1, 1))
    assert (found.start, found.end) == (date(2026, 12, 1), date(2026, 12, 31))
    assert sums.days_for("last_days", 7, today=date(2027, 1, 3)).start == date(2026, 12, 28)


def test_a_month_that_is_not_over_is_held_against_as_much_of_the_last(clock):
    clock(ist(2027, 1, 10))
    open_shop(TEA, invoices=[bill(sold("tea", 1, amount), at=when) for amount, when in ((300, ist(2027, 1, 3)), (200, ist(2026, 12, 9)), (5000, ist(2026, 12, 28)))])
    assert amounts(Talk()("sales this month")) == [300, 200]


# Was wrong once. sums.before: 31 days from 1 February run into 3 March, so this month's own sales count as last month's. On 31 December it is 1 December
@pytest.mark.parametrize("now, lately", [(ist(2027, 3, 31, 20), ist(2027, 3, 2)), (ist(2026, 12, 31, 20), ist(2026, 12, 1))], ids=["31 March", "31 December"])
def test_on_the_last_day_of_a_long_month_nothing_counts_twice(clock, now, lately):
    clock(now)
    month_before = lately.replace(day=10, month=(lately.month - 2) % 12 + 1)
    open_shop(TEA, invoices=[bill(sold("tea", 1, 500), at=lately), bill(sold("tea", 1, 1000), at=month_before)])
    assert amounts(Talk()("sales this month")) == [500, 1000]


# Was wrong once. sums.before: 'before' November is 2 to 31 October. The app (ReportRange.before) takes the whole month, and so does anybody who asks
def test_last_month_is_held_against_the_whole_month_before(clock):
    clock(ist(2026, 12, 25))
    open_shop(TEA, invoices=[bill(sold("tea", 1, amount), at=when) for amount, when in ((100, ist(2026, 11, 5)), (5000, ist(2026, 10, 1)), (50, ist(2026, 10, 31)))])
    assert amounts(Talk()("sales last month"))[:2] == [100, 5050]


# Was wrong once. sums.days_for('this_year') begins on 1 January; the app's Reports page (ReportPreset.thisYear) on 1 April, as the taxman counts it
def test_this_year_begins_in_april_as_on_the_reports_page():
    assert sums.days_for("this_year", today=date(2027, 2, 10)).start == date(2026, 4, 1)


def test_two_times_in_one_question_are_held_against_each_other(clock):
    clock(ist(2026, 12, 24, 20))
    open_shop(TEA, invoices=[bill(sold("tea", 1, amount, 4), at=when) for amount, when in ((300, ist(2026, 12, 23)), (100, ist(2026, 11, 20)), (50, ist(2026, 11, 28)))])
    reply = Talk()("is mahine aur pichle mahine ki sale compare karo", maybe=[{"do": "look", "about": "sales", "when": w} for w in ("this_month", "last_month")])
    assert {300, 150} <= set(amounts(reply)) and reply["sections"] is None
    assert reply["visual"]["type"] == "comparison"


# ---------------------------------------------------------------------------
# Money still to come, and money that came
# ---------------------------------------------------------------------------


@pytest.fixture
def owing():
    open_shop(TEA, customers=customers("Asha", "Ravi", "Meena", "Dev"), invoices=[
        bill(sold("tea", 1, 5000), to="Asha", paid=1000, due=-10, days=20), bill(sold("tea", 1, 700), to="Asha", paid=0, due=5, days=3), bill(sold("tea", 1, 900), to="Ravi", paid=0, due=0, days=3),
        bill(sold("tea", 1, 800), to="Meena", paid=0, status="draft"), bill(sold("tea", 1, 800), to="Meena", paid=0, status="cancelled"), bill(sold("tea", 1, 400), to="Dev", paid=100, creditedAmount=300),
    ])
    return Talk()


def test_who_owes_is_everybody_with_an_unpaid_bill_late_or_not(owing):
    """Only late bills were counted once: 4,943 instead of 7,327."""
    reply = owing("who owes me money")
    assert "2 people owe you ₹5,600" in words_of(reply) and "₹4,000 of it is late" in words_of(reply)
    assert "Meena" not in reply["answer"] and "Dev" not in reply["answer"]


def test_who_is_late_is_only_who_is_late(owing):
    assert "Asha owes you ₹4,000" in words_of(owing("who is late to pay"))


def test_due_today_is_not_late(owing):
    said = words_of(owing("ravi ka udhaar"))
    assert "₹900" in said and "late nahi" in said


def test_a_bill_is_late_from_midnight_in_india(clock):
    """To be paid by the 24th. At half past midnight it is the 25th here, and not yet in London."""
    due = bill(sold("tea", 1, 500), at=ist(2026, 12, 10), to="Asha", paid=0, dueDate=ist(2026, 12, 24, 0, 0))
    for now, late in ((ist(2026, 12, 24, 23, 30), False), (ist(2026, 12, 25, 0, 30), True)):
        clock(now)
        open_shop(TEA, customers=customers("Asha"), invoices=[due])
        assert ("1 day" in words_of(Talk()("how much does asha owe"))) is late


def test_what_is_left_after_a_payment_is_worked_out(owing):
    said = words_of(owing("agar asha 2000 de de to kitna bachega", read={"do": "look", "about": "owed", "party": "Asha", "amount": 2000}))
    assert "₹2,700" in said


def test_money_counts_on_the_day_it_is_paid_and_not_the_day_of_the_bill():
    open_shop(TEA, customers=customers("Asha"), invoices=[bill(sold("tea", 5, 10), days=50, to="Asha", paid_on=fact_layer._now(), how="upi"), bill(sold("tea", 1, 10), how="cash")])
    talk = Talk()
    assert amounts(talk("sales today"))[0] == 10
    assert amounts(talk("aaj kitna paisa aaya")) == [60, 50, 10]
    assert "Asha" in talk("asha ne kab paise diye the", read={"do": "look", "about": "paid_in", "party": "Asha"})["answer"]


def test_what_the_shop_owes_comes_from_its_purchase_bills():
    bills = [bill(sold("tea", 1, 5000), invoiceType="purchase", paid=2000, vendorId="v1", vendorName="Metro", due=-3), bill(sold("tea", 1, 500), invoiceType="purchase", vendorId="v2", vendorName="Paid Off")]
    open_shop(TEA, invoices=bills, vendors=[{"id": "v1", "name": "Metro"}])
    assert "Metro ₹3,000" in words_of(Talk()("whom do i have to pay"))
    open_shop(TEA, invoices=[bill(sold("tea", 1, 10))])
    assert "no purchase bills" in words_of(Talk()("whom do i have to pay"))


# ---------------------------------------------------------------------------
# What was spent
# ---------------------------------------------------------------------------

SPENT = [("rent", "", 8000), ("utilities", "", 1200), ("other", "Tea", 90)]


@pytest.fixture
def spending():
    open_shop(TEA, expenses=[{"category": c, "customCategory": own, "amount": a, "taxAmount": 0, "expenseDate": fact_layer._now(), "status": "paid"} for c, own, a in SPENT]
              + [{"category": "rent", "amount": 7777, "expenseDate": ist(2020, 1, 1), "status": "paid"}])
    return Talk()


def test_what_was_spent_is_added_up(spending):
    said = words_of(spending("how much did i spend today"))
    assert "₹9,290" in said and "rent: ₹8,000" in said
    assert amounts(spending("chai pe kitna kharch hua", read={"do": "look", "about": "spent", "words": "tea", "when": "today"})) == [90]


# Was wrong once. answers._spent: with no head of that name it answers with everything, 'You spent 9,290', as if that were the petrol
@pytest.mark.parametrize("on, amount", [("petrol", None), ("electricity", 1200)])
def test_what_was_spent_on_one_thing_is_not_everything(spending, on, amount):
    found = amounts(spending(f"{on} pe kitna kharch hua yaar", read={"do": "look", "about": "spent", "words": on, "when": "today"}))
    assert found == ([] if amount is None else [amount])


# Was wrong once. answers._spent holds the words of the question against the head letter by letter. The model writes 'tea' for 'chai pe 50 lage' and 'chai nashta' for the next one: 'nothing is written for tea'
@pytest.mark.parametrize("head, asked", [("Chai pani", "tea"), ("Tea", "chai")])
def test_tea_and_chai_are_one_expense(head, asked):
    open_shop(TEA, expenses=[{"category": "other", "customCategory": head, "amount": 90, "expenseDate": fact_layer._now(), "status": "paid"}])
    assert "₹90" in words_of(Talk()(f"{asked} pe kitna laga aaj", read={"do": "look", "about": "spent", "words": asked, "when": "today"}))


# ---------------------------------------------------------------------------
# Best and worst
# ---------------------------------------------------------------------------


def test_what_sells_most_goes_by_pieces_and_says_so_when_money_says_otherwise():
    open_shop([product("Toffee", price=1), product("Ghee", price=600)], invoices=[bill(sold("toffee", 90, 1), sold("ghee", 2, 600))])
    said = words_of(Talk()("best sellers"))
    assert said.startswith("Superhit! Toffee sold most") or "Toffee sold most" in said
    assert "By money it is Ghee: ₹1,200" in said


def test_a_day_is_the_best_by_what_it_brings_each_time(clock):
    """Five Mondays against four Tuesdays is not a better Monday."""
    clock(ist(2026, 12, 24, 20))
    days = [ist(2026, 12, 24, 10) - timedelta(days=n) for n in range(30)]
    open_shop(TEA, invoices=[bill(sold("tea", 1, 3000 if fact_layer.local_day(d).weekday() == 5 else 500), at=d) for d in days])
    said = words_of(Talk()("which day do i sell the most usually", read={"do": "look", "about": "sales", "per": "weekday", "rank": "most"}))
    assert "Saturday" in said and "₹3,000" in said


def test_a_walk_in_is_nobodys_best_customer():
    open_shop(TEA, customers=customers("Asha"), invoices=[bill(sold("tea", 1, 9000)), bill(sold("tea", 1, 100), to="Asha")])
    assert "Asha" in words_of(Talk()("who buys the most here", read={"do": "look", "about": "sales", "per": "customer", "rank": "most"}))


# Was wrong once. answers._sales_per: asked for the earnings per customer it says 'Asha bought the most: 36'. She bought for 90, and that is not the most
def test_what_a_customer_brings_in_is_not_what_they_buy():
    open_shop([product("Tea"), product("Mug")], customers=customers("Asha", "Ravi"), invoices=[bill(sold("tea", 9, 10, 6), to="Asha"), bill(sold("mug", 1, 200, 195), to="Ravi")])
    said = words_of(Talk()("from which customer do i earn the most", read={"do": "look", "about": "earned", "per": "customer", "rank": "most"}))
    assert "Asha" in said and "₹36" in said and "bought the most" not in said


# Was wrong once. answers._sales_per: per weekday 'each' is worked out from r.paid, also when the earnings were asked for: the busiest day is called the one that earns most, with its sales as the profit
def test_the_day_that_earns_most_goes_by_the_profit(clock):
    """Saturdays sell 3,000 and leave 30. Mondays sell 1,000 and leave 500."""
    clock(ist(2026, 12, 24, 20))
    days = [ist(2026, 12, 24, 10) - timedelta(days=n) for n in range(28)]
    sells = {5: (3000, 2970), 0: (1000, 500)}
    open_shop(TEA, invoices=[bill(sold("tea", 1, *sells[fact_layer.local_day(d).weekday()]), at=d) for d in days if fact_layer.local_day(d).weekday() in sells])
    said = words_of(Talk()("on which day do i earn the most usually", read={"do": "look", "about": "earned", "per": "weekday", "rank": "most"}))
    assert "Monday" in said and "₹500" in said


# Was wrong once. answers._sales_per knows sales and earnings only: asked who has the most bills, it names the one who paid most, and gives the money
def test_the_most_bills_is_a_count_of_bills():
    open_shop(TEA, customers=customers("Asha", "Ravi"), invoices=[*[bill(sold("tea", 1, 10, 6), to="Asha") for _ in range(4)], bill(sold("tea", 90, 10, 6), to="Ravi")])
    said = words_of(Talk()("which customer has the most bills with us", read={"do": "look", "about": "bills", "per": "customer", "rank": "most"}))
    assert "Asha" in said and " 4" in said


# Was wrong once. answers._sales: per='place' is dropped, and 'which place sells more' is answered with the total, as if that were it
def test_sales_by_place_are_not_answered_with_the_total():
    """Bills do not say from which shelf. Then she has to say that."""
    open_shop([product("Tea", 50, price=10, cost=6, location_quantities={"Shop": 30, "Godown": 20})], invoices=[bill(sold("tea", 5, 10, 6))])
    said = words_of(Talk()("which place sells more shop or godown", read={"do": "look", "about": "sales", "per": "place", "rank": "most"}))
    assert "place" in said.lower() or "Godown" in said or "can't" in said


# Was wrong once. answers._sales_per shares a weekday's sales over all such days of the month, also those before the first bill: one Tuesday with 600 is 'Tuesday is your best day, about 150 each time'
def test_three_days_do_not_make_a_best_weekday(clock):
    clock(ist(2026, 12, 24, 20))
    open_shop(TEA, invoices=[bill(sold("tea", 1, amount), at=ist(2026, 12, day)) for day, amount in ((22, 600), (23, 300), (24, 100))])
    said = words_of(Talk()("which day do i sell the most usually", read={"do": "look", "about": "sales", "per": "weekday", "rank": "most"}))
    assert "best day" not in said or "₹600" in said, said


# Was wrong once. answers.over_time gives a percentage for any two times: seven days of 100 each are '77% less' than thirty of them
def test_a_week_is_not_less_than_a_month(clock):
    """As the test for half a month says: what is not as long is not held against it."""
    clock(ist(2026, 12, 24, 20))
    open_shop(TEA, invoices=[bill(sold("tea", 1, 100), days=d) for d in range(30)])
    look = {"do": "look", "about": "sales", "when": "last_days"}
    said = words_of(Talk()("sales of 7 days and of 30 days", read=[{**look, "days": 7}, {**look, "days": 30}]))
    assert "₹700" in said and "₹3,000" in said and "%" not in said
