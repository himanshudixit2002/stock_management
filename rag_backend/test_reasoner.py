"""The shop graph, the planner and the solver.

Expected figures are worked out by hand in the comments, not read back from the
code under test. The questions are the ones the answer bank used to get wrong:
it matched "low stock" and dropped "in Dairy".
"""

import testkit  # sets OFFLINE_MODE

from datetime import datetime, timedelta, timezone

import planner
import pytest
import reasoner
from bulk import is_bulk_write
from knowledge_graph import graph_for
from verify import ungrounded_figures

CID = "reasoner_test"


def _iso(days):
    return (datetime.now(timezone.utc) + timedelta(days=days)).isoformat()


def _product(pid, name, stock, minimum, category, cost, price, shelf, supplier, shelves=None):
    return {
        "id": pid, "barcode": pid.upper(), "name": name, "stock": stock, "min_threshold": minimum,
        "category": category, "cost_price": cost, "selling_price": price, "location": shelf,
        "location_quantities": shelves or {shelf: stock}, "vendor_name": supplier,
    }


PRODUCTS = [
    _product("milk", "Amul Milk 1L", 6, 20, "Dairy", 50, 60, "Front Shelf", "Amul Distributors"),
    _product("butter", "Amul Butter 500g", 0, 10, "Dairy", 230, 275, "Cold Room", "Amul Distributors"),
    _product("curd", "Mother Dairy Curd 400g", 45, 15, "Dairy", 30, 35, "Cold Room", "Mother Dairy"),
    _product("salt", "Tata Salt 1kg", 120, 30, "Grocery", 20, 28, "Godown", "Metro Wholesale",
             {"Godown": 100, "Front Shelf": 20}),
    _product("atta", "Aashirvaad Atta 5kg", 8, 12, "Grocery", 210, 245, "Godown", "Metro Wholesale"),
    _product("parle", "Parle-G 800g", 200, 40, "Snacks", 70, 85, "Front Shelf", "Metro Wholesale"),
    _product("lays", "Lays Magic Masala", 3, 25, "Snacks", 16, 20, "Front Shelf", "PepsiCo India"),
    _product("mystery", "Mystery Box", 10, 2, "Snacks", 0, 50, "Front Shelf", ""),
]
# Two sales of 9 milk, one of 4 parle, inside the 90-day window.
TRANSACTIONS = [
    {"id": f"t{i}", "productId": pid, "type": "stock_out", "quantity": qty, "date": _iso(-day)}
    for i, (pid, qty, day) in enumerate([("milk", 9, 2), ("milk", 9, 9), ("parle", 4, 3)])
]
BATCHES = [
    {"id": "b1", "productId": "milk", "productName": "Amul Milk 1L", "batchNumber": "M1",
     "quantity": 4, "expiryDate": _iso(3), "status": "active"},
    {"id": "b2", "productId": "curd", "productName": "Mother Dairy Curd 400g", "batchNumber": "C1",
     "quantity": 20, "expiryDate": _iso(6), "status": "active"},
]
INVOICES = [
    {"id": "i1", "invoiceNumber": "INV-1", "invoiceType": "sales", "status": "sent",
     "customerId": "c1", "customerName": "Sharma Traders", "grandTotal": 15000, "amountPaid": 2500,
     "dueDate": _iso(-18), "items": [{"productId": "salt", "productName": "Tata Salt 1kg", "quantity": 100}]},
    {"id": "i2", "invoiceNumber": "INV-2", "invoiceType": "sales", "status": "sent",
     "customerId": "c2", "customerName": "Patel Stores", "grandTotal": 4200, "amountPaid": 0,
     "dueDate": _iso(-5), "items": []},
    {"id": "i3", "invoiceNumber": "PUR-1", "invoiceType": "purchase", "status": "paid",
     "vendorName": "Corner Imports", "grandTotal": 500, "amountPaid": 500, "invoiceDate": _iso(-30),
     "items": [{"productId": "mystery", "productName": "Mystery Box", "quantity": 10},
               {"productId": "salt", "productName": "Tata Salt 1kg", "quantity": 5}]},
]


@pytest.fixture(scope="module")
def facts():
    return testkit.seed(
        PRODUCTS, company_id=CID, batches=BATCHES, invoices=INVOICES,
        customers=[{"id": "c1", "name": "Sharma Traders"}, {"id": "c2", "name": "Patel Stores"}],
        transactions=TRANSACTIONS,
    )


def ask(facts, question, history=None, **kwargs):
    plan = planner.plan(question, graph_for(facts), history)
    return reasoner.reason(plan, facts, **kwargs)


# ---------------------------------------------------------------------------
# A qualifier is never dropped
# ---------------------------------------------------------------------------

@pytest.mark.parametrize(
    "question, present, absent",
    [
        ("low stock in Dairy", ["Amul Milk", "Amul Butter"], ["Lays", "Atta", "Curd"]),
        ("which Metro Wholesale products are low?", ["Aashirvaad Atta"], ["Lays", "Amul"]),
        ("what is out of stock in the Cold Room", ["Amul Butter"], ["Amul Milk", "Curd"]),
        # Retail: 200*85 + 3*20 + 10*50 = 17,560. Cost: 200*70 + 3*16 = 14,048.
        ("total value of Snacks", ["17,560.00", "14,048.00"], []),
        # 100 of the 120 salt are in Godown, plus 8 atta.
        ("how much stock is in Godown", ["108 units"], ["128"]),
        ("products priced above 100", ["Amul Butter", "Aashirvaad Atta"], ["Parle", "Milk"]),
        ("show products under 30 rupees", ["Tata Salt", "Lays"], ["Curd", "Parle"]),
        ("products with less than 10 units", ["Amul Milk", "Amul Butter", "Atta", "Lays"], ["Mystery"]),
        ("cheapest product in Grocery", ["Tata Salt 1kg", "28.00"], ["Lays"]),
        ("most expensive product", ["Amul Butter 500g", "275.00"], []),
        ("which expiring items are also low on stock", ["Amul Milk"], ["Curd"]),
        ("Dairy mein kya kam hai", ["Amul Milk", "Amul Butter"], ["Lays"]),
    ],
)
def test_scope_and_conditions(facts, question, present, absent):
    found = ask(facts, question)
    assert found is not None, "left to the answer bank, which would drop the qualifier"
    for text in present:
        assert text in found.text
    for text in absent:
        assert text not in found.text


def test_average_leaves_out_what_is_unknown(facts):
    # Parle 15/85 = 17.6%, Lays 4/20 = 20.0%. Mystery Box has no cost price, and
    # treating that as a 100% margin would make the average 45.9%.
    text = ask(facts, "average margin in Snacks").text
    assert "18.8%" in text
    assert "left out 1 product" in text


def test_groups_and_ranks(facts):
    # Snacks 17,560; Grocery 120*28 + 8*245 = 5,320; Dairy 360 + 1,575 = 1,935.
    text = ask(facts, "which category has the most stock value").text
    assert text.startswith("**Snacks** has the most retail value: **17,560.00**")
    assert "5,320.00" in text and "1,935.00" in text
    assert ask(facts, "which supplier has the most low stock items").text.startswith("**Amul Distributors**")


# ---------------------------------------------------------------------------
# Every part of a message is answered
# ---------------------------------------------------------------------------

def test_two_questions_get_two_answers(facts):
    found = ask(facts, "what is low on stock and who owes me money?")
    assert len(found.parts) == 2 and not found.unanswered
    assert "Lays" in found.parts[0].text
    assert "12,500.00" in found.parts[1].text and "4,200.00" in found.parts[1].text
    assert [s["title"] for s in found.sections] == ["What is low on stock", "Who owes me money"]
    assert found.steps[-1].detail == "2 of 2"
    counted = {r["kind"]: r["count"] for r in found.evidence(facts)["records"]}
    assert counted == {"products": 4, "customers": 2, "invoices": 2}


def test_price_of_one_and_stock_of_another(facts):
    found = ask(facts, "price of Tata Salt and how many Parle-G do I have")
    assert "28.00" in found.parts[0].text
    assert "200 pcs" in found.parts[1].text


def test_their_means_the_products_just_named(facts):
    # The low Dairy items are 6 milk at 60 and no butter: 360.
    found = ask(facts, "how many Dairy items are low and what's their value?")
    assert found.parts[0].text.startswith("**2 Dairy products** are low")
    assert "360.00" in found.parts[1].text


def test_a_part_nobody_can_answer_is_named(facts):
    found = ask(facts, "what is low in Dairy and why is the sky blue")
    assert found.unanswered == ["why is the sky blue"]
    assert "Not answered yet" in found.text and "sky blue" in found.text


def test_conditional_is_one_question(facts):
    assert "4,200.00" in ask(facts, "if Sharma Traders pays, how much is still overdue?").text


# ---------------------------------------------------------------------------
# Joins
# ---------------------------------------------------------------------------

@pytest.mark.parametrize(
    "question, present",
    [
        ("who supplies Amul Milk", "Amul Distributors"),
        ("what does Metro Wholesale supply", "Tata Salt"),
        ("where is Tata Salt kept", "Front Shelf"),
        ("which customers bought Tata Salt", "Sharma Traders"),
        ("how much does Sharma owe me", "12,500.00"),
        ("how much does Verma owe me", "don't have a customer called **Verma**"),
        ("who owes me the most", "Sharma Traders"),
        # 4 milk at 50 and 20 curd at 30: 800.
        ("what will I lose if the expiring stock is not sold", "800.00"),
        ("which has more margin, Parle-G or Tata Salt?", "**Tata Salt 1kg** has the higher margin"),
        ("is Parle-G low on stock?", "No, **Parle-G 800g** is not low"),
    ],
)
def test_joins(facts, question, present):
    assert present in ask(facts, question).text


def test_supplier_comes_from_purchases_when_none_is_set(facts):
    assert "last bought **Mystery Box** from **Corner Imports**" in ask(facts, "who supplies Mystery Box").text
    assert "Mystery Box" in ask(facts, "products from Corner Imports").text
    # A set supplier is not overruled by one stray purchase.
    assert "**Metro Wholesale** supplies **Tata Salt" in ask(facts, "who supplies Tata Salt").text


def test_comparison_card_matches_its_text(facts):
    visual = ask(facts, "compare Tata Salt and Parle-G").visual
    assert visual["type"] == "comparison"
    margin = next(r for r in visual["rows"] if r["label"] == "Margin")
    assert margin["values"] == [28.6, 17.6] and margin["best"] == 0
    # More stock is not better stock.
    assert next(r for r in visual["rows"] if r["label"] == "Stock")["best"] is None


# ---------------------------------------------------------------------------
# Not guessing
# ---------------------------------------------------------------------------

def test_unknown_name_is_reported_not_ignored(facts):
    text = ask(facts, "low stock in Electronics").text
    assert "Electronics" in text and "Dairy" in text and "Amul" in text
    assert "Lays" not in text


def test_a_shared_name_shows_each_product_rather_than_one_total(facts):
    text = ask(facts, "how many Amul do i have").text
    assert "Amul Milk 1L** | 6" in text and "Amul Butter 500g** | 0" in text


def test_one_slip_does_not_sink_the_answer(facts):
    both = ask(facts, "hat is low on stock and who owes me money")
    assert not both.unanswered
    assert "Lays" in both.parts[0].text and "didn't recognise “hat”" in both.parts[0].text
    # On its own it goes to the model first, and is answered here only if that fails.
    assert ask(facts, "hat is low on stock", bank_tried=True) is None
    assert "Lays" in ask(facts, "hat is low on stock", bank_tried=True, last_resort=True).text
    # A word where a name belongs is never skipped over.
    assert "Lays" not in ask(facts, "low stock in Hats", bank_tried=True, last_resort=True).text


def test_amounts_carry_the_shop_currency(facts):
    import money

    money.use("₹")
    try:
        assert "**₹17,560.00**" in ask(facts, "total value of Snacks").text
        assert money.money(-5) == "-₹5.00"
    finally:
        money.use("")


def test_stock_chart_shows_the_minimum(facts):
    chart = ask(facts, "how many products are low on stock?").visual
    milk = next(i for i in chart["items"] if i["label"] == "Amul Milk 1L")
    # 6 left at 18 sold in 90 days, 0.2 a day.
    assert milk["target"] == 20 and milk["secondary"] == "min 20 · lasts 30 days"
    assert chart["replaces_table"] is True


def test_typo_is_corrected_out_loud(facts):
    found = ask(facts, "total value of Snaks")
    assert "17,560.00" in found.text
    assert any("Snacks" in s.step for s in found.steps)


@pytest.mark.parametrize(
    "question",
    [
        "how do I grow my business", "what's trending in the market", "hi", "how can you help me",
        "how many pending purchase orders do I have", "why is my profit falling", "explain ABC analysis",
        "show low stock", "who are you and what can you do",
    ],
)
def test_leaves_other_questions_alone(facts, question):
    assert ask(facts, question) is None


@pytest.mark.parametrize(
    "question, write",
    [
        ("add 5 units of Amul Milk", True),
        ("please order 10 Parle-G from Metro Wholesale", True),
        ("can you remove 3 Lays", True),
        ("Parle-G 10 add kar do", True),
        ("low stock in Dairy", False),
        ("products with less than 10 units", False),
        ("what should I order from Amul Distributors", False),
        ("make a list of low stock in Dairy", False),
        ("order history", False),
    ],
)
def test_questions_are_not_instructions(question, write):
    assert planner.is_write(question) is write


def test_bulk_router_knows_what_the_bulk_parser_knows():
    assert is_bulk_write("restock everything that's low")
    assert not is_bulk_write("what is everything that's low")


@pytest.mark.parametrize(
    "question, present, absent",
    [
        ("low stock but not Dairy", ["Atta", "Lays"], ["Amul"]),
        ("products except Snacks and Dairy", ["Tata Salt", "Atta"], ["Parle", "Amul", "Curd"]),
        ("products priced above 30 and below 100", ["Amul Milk", "Parle", "Curd"], ["Butter", "Lays"]),
        # Curd sells nothing and milk 18; Snacks sold 4 parle.
        ("Dairy or Snacks, which sells more?", ["**Dairy** sells the most: **18 units**"], []),
        ("how many Tata Salt in Front Shelf", ["20 pcs", "Front Shelf"], ["120"]),
        ("do we have Parle-G in Cold Room", ["no **Parle-G 800g** in Cold Room", "Front Shelf"], []),
        # Sharma 15,000 against Patel 4,200.
        ("who is my best customer", ["**Sharma Traders** is your biggest customer", "15,000.00"], []),
        ("how many customers do I have", ["2 customers"], []),
        ("products expiring tomorrow", ["No products expire by tomorrow"], []),
    ],
)
def test_turns_and_narrowings(facts, question, present, absent):
    text = ask(facts, question).text
    for want in present:
        assert want in text
    for unwanted in absent:
        assert unwanted not in text


@pytest.mark.parametrize(
    "question",
    [
        "why is Amul Butter out of stock",
        "low stock but not the seasonal ones",
        "what did I buy from Metro Wholesale",
        "sales in Dairy last week",
    ],
)
def test_what_it_cannot_read_is_never_half_answered(facts, question):
    assert ask(facts, question, bank_tried=True, last_resort=True) is None


def test_the_bank_is_not_given_a_question_it_would_widen(facts):
    graph = graph_for(facts)
    assert planner.plan("low stock but not the seasonal ones", graph).queries[0].narrower_than_read
    assert not planner.plan("show low stock", graph).queries[0].narrower_than_read


def test_invoices_stay_behind_their_permission(facts):
    for question in ("how much does Sharma owe me", "which customers bought Tata Salt"):
        text = ask(facts, question, can_view_invoices=False).text
        assert "not allowed" in text
        assert "12,500" not in text and "Sharma Traders" not in text
    # The other half of the message is still answered.
    both = ask(facts, "low stock in Dairy and who owes me money", can_view_invoices=False)
    assert "Amul Milk" in both.text and "12,500" not in both.text


# ---------------------------------------------------------------------------
# Follow-ups
# ---------------------------------------------------------------------------

def test_what_about(facts):
    history = [{"role": "user", "content": "low stock in Dairy"}, {"role": "model", "content": "…"}]
    text = ask(facts, "what about Snacks?", history).text
    assert "Lays" in text and "Amul" not in text
    # And again, on top of the follow-up.
    history += [{"role": "user", "content": "what about Snacks?"}]
    assert "Aashirvaad" in ask(facts, "and Grocery?", history).text
    # A follow-up that names its own measure does not inherit the old one.
    stock = [{"role": "user", "content": "how many Parle-G did we sell"}]
    assert "sold" in ask(facts, "and Tata Salt?", stock).text
    assert ask(facts, "and Tata Salt price?", stock) is None
    assert planner.is_follow_up("what about Snacks?")
    assert not planner.is_follow_up("what is low in Snacks")


# ---------------------------------------------------------------------------
# The model's side of the same solver
# ---------------------------------------------------------------------------

def test_query_tool_computes(facts):
    out = reasoner.query_inventory({"category": "snacks", "measure": "value", "calculate": "total"}, facts)
    assert out["total"] == 17560.0
    assert "error" in reasoner.query_inventory({"category": "Electronics"}, facts)
    grouped = reasoner.query_inventory({"group_by": "category", "measure": "value", "order": "highest"}, facts)
    assert grouped["groups"][0] == {"name": "Snacks", "value": 17560.0, "products": 3}


def test_judge_notices_what_was_skipped(facts):
    question = "how do Dairy and Snacks compare for a festival offer"
    assert reasoner.unaddressed(question, "Dairy is your best bet.", facts) == ["Snacks"]
    assert reasoner.unaddressed(question, "Dairy beats Snacks.", facts) == []


def test_ungrounded_figures():
    sources = ["total 17560.00, margin 18.83, 120 units"]
    assert ungrounded_figures("Worth 17,560 at an 18.8% margin across 120 units.", sources) == []
    assert ungrounded_figures("Worth 21,400 in all.", sources) == ["21,400"]
    # Advice is not a claim about the records.
    assert ungrounded_figures("Try 3 bundles at 10% off before 2027.", sources) == []


def test_evidence_counts_what_was_used(facts):
    found = ask(facts, "low stock in Dairy")
    out = found.evidence(facts)
    assert out["records"] == [{"kind": "products", "count": 2}]
    assert datetime.fromisoformat(out["as_of"]).tzinfo is not None


def test_moving_stock_between_shelves_changes_the_fingerprint(facts):
    moved = [dict(p) for p in PRODUCTS]
    moved[3] = {**moved[3], "location_quantities": {"Godown": 60, "Front Shelf": 60}}
    again = testkit.seed(moved, company_id="reasoner_moved")
    same = testkit.seed(PRODUCTS, company_id="reasoner_same")
    assert again.fingerprint != same.fingerprint
