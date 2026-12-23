"""What was sold today, this week or on the best day, from the shop's own bills."""

import testkit  # noqa: F401  (sets OFFLINE_MODE)

import asyncio
from datetime import date, datetime, timedelta, timezone

import embedder
import pytest
import sales_days
from evals import kirana, recorded

# Thursday noon in India.
NOW = datetime(2026, 12, 24, 6, 30, tzinfo=timezone.utc)
CID = "day-sales"


def _bill(n, days_ago, total, status="paid", items=(), credited=0, kind="sales", hour=12):
    when = NOW - timedelta(days=days_ago) + timedelta(hours=hour - 12)
    return {
        "id": f"b{n}", "invoiceNumber": f"B{n}", "invoiceType": kind, "status": status, "customerId": "", "customerName": "Walk-in",
        "grandTotal": total, "amountPaid": total, "creditedAmount": credited, "invoiceDate": when.isoformat(), "dueDate": when.isoformat(),
        "items": [
            {"productId": p, "productName": p, "quantity": q, "unitPrice": price, **({"unitCostAtSale": cost} if cost is not None else {})}
            for p, q, price, cost in items
        ],
    }


BILLS = [
    _bill(1, 0, 140, items=[("k_maggi", 10, 14, 11)]),
    _bill(2, 0, 360, items=[("k_maggi", 5, 14, 11), ("k_parle", 3, 85, None)]),
    _bill(3, 1, 900), _bill(4, 1, 100, credited=40),
    _bill(5, 3, 700), _bill(6, 8, 2000), _bill(7, 24, 5000), _bill(8, 30, 1000),
    # None of these is a sale.
    _bill(20, 0, 9999, status="draft"), _bill(21, 0, 8888, status="cancelled"), _bill(22, 0, 7777, kind="purchase"),
    # Half past midnight today in India is still yesterday in London.
    _bill(9, 0, 50, hour=0.6),
]


@pytest.fixture(autouse=True)
def _noon(monkeypatch):
    monkeypatch.setattr(sales_days, "_now", lambda: NOW)
    embedder.set_embedder(recorded.Recorded())
    yield
    embedder.set_embedder(None)


@pytest.fixture(scope="module")
def facts():
    return testkit.seed([dict(p) for p in kirana.PRODUCTS], company_id=CID, invoices=BILLS)


def ask(facts, question, session="d", permissions=("*",)):
    from graph import rag_pipeline

    return asyncio.run(rag_pipeline.ainvoke({
        "question": question, "alternatives": [], "retries": 0, "history": [], "company_id": CID, "business_type": "retail_store",
        "session_id": f"{session}{question}", "facts": facts, "permissions": set(permissions), "client_actions": True,
    }))


@pytest.mark.parametrize("question, parts", [
    ("how much did i sell today", ("550", "3", "bills", "960")),
    ("aaj kitni bikri hui", ("550", "3", "960")),
    ("आज की सेल कितनी हुई", ("550", "3")),
    ("what were yesterday's sales", ("960", "2")),
    ("kal kitna becha", ("960", "2")),
    ("how much did i sell this week", ("2,210", "6", "2,000")),
    ("pichle hafte ki bikri", ("2,000",)),
    ("total sales this month", ("4,210", "7", "6,000")),
    ("last month sale", ("6,000", "2")),
    ("sales in the last 7 days", ("2,210", "6")),
    ("pichle 10 din mein kitna becha", ("4,210",)),
])
def test_sales_of_a_day_a_week_or_a_month(facts, question, parts):
    said = ask(facts, question)["generation"]
    first = said.split("\n\n")[0]
    for part in parts:
        assert part in first, said


def test_profit_is_given_only_where_the_cost_is_known(facts):
    said = ask(facts, "how much did i earn today")["generation"]
    # 15 Maggi at 3 each. Parle-G had no buying price on the bill.
    assert "profit on it is **45" in said.replace("₹", "") and "no buying price" in said


def test_one_product_in_some_days(facts):
    assert "**15 pcs** of **Maggi" in ask(facts, "how many maggi did i sell today")["generation"]


@pytest.mark.parametrize("question", [
    "sold 5 maggi today", "aaj 5 maggi bik gaye", "best sellers this month", "what should i order this week",
    "who owes me money this month", "how do i grow my sales this month",
])
def test_what_is_not_about_a_days_sales_is_left_alone(facts, question):
    state = ask(facts, question)
    assert (state.get("understood") or {}).get("meaning") != "by_day"
    assert "bills" not in (state.get("generation") or "").split("\n\n")[0].lower()


def test_telling_it_what_was_sold_still_opens_a_card(facts):
    assert (ask(facts, "sold 5 maggi today")["pending_action"] or {}).get("tool") == "update_stock"


def test_a_day_with_no_bill_says_so():
    quiet = testkit.seed([dict(p) for p in kirana.PRODUCTS], company_id="quiet", invoices=[_bill(1, 1, 900)])
    said = ask(quiet, "aaj ki sale")["generation"]
    assert "koi bill nahi" in said and "900" in said


def test_no_bills_at_all_is_not_a_zero():
    none = testkit.seed([dict(p) for p in kirana.PRODUCTS], company_id="none")
    said = ask(none, "how much did i sell today")["generation"]
    assert "no sales bills" in said and "0" not in said


def test_bills_need_permission(facts):
    said = ask(facts, "how much did i sell today", "no", permissions=())["generation"]
    assert "View Invoices" in said and "550" not in said


def test_the_best_weekday_is_found_from_enough_days():
    bills = [_bill(n, n, 3000 if (NOW.date() - timedelta(days=n)).weekday() == 5 else 500) for n in range(40)]
    busy = testkit.seed([dict(p) for p in kirana.PRODUCTS], company_id="busy", invoices=bills)
    assert "**Saturday** is your best day, about **" in ask(busy, "which day do i sell the most")["generation"]
    assert "**Shanivaar**" in ask(busy, "kis din sabse zyada bikri hoti hai")["generation"]


def test_a_few_days_are_not_enough_to_name_a_weekday(facts):
    said = ask(facts, "which day do i sell the most")["generation"]
    assert "two weeks" in said and "5,000" in said


@pytest.mark.parametrize("said, start, end", [
    ("today", 24, 24), ("yesterday", 23, 23), ("parso", 22, 22), ("this week", 21, 24), ("last week", 14, 20),
    ("this month", 1, 24), ("last 3 days", 22, 24), ("pichle 2 hafte", 11, 24),
])
def test_the_days_meant(said, start, end):
    found = sales_days.period(said, date(2026, 12, 24))
    assert (found.start.day, found.end.day) == (start, end)


