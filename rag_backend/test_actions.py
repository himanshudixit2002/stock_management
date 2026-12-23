"""Requests the app carries out: heard right, checked first, refused honestly."""

import testkit  # sets OFFLINE_MODE

import asyncio
import dataclasses
import subprocess
import sys
from datetime import datetime, timedelta, timezone

import actions
import pytest
from facts import fact_store
from graph import rag_pipeline
from pending import pending_actions

CID = "actions_test"


def _day(n):
    return (datetime.now(timezone.utc) + timedelta(days=n)).isoformat()


def _product(pid, name, shelves, category, cost, price, supplier):
    return {
        "id": pid, "barcode": pid.upper(), "name": name, "stock": sum(shelves.values()), "min_threshold": 10,
        "category": category, "cost_price": cost, "selling_price": price, "location": next(iter(shelves)),
        "location_quantities": shelves, "vendor_name": supplier,
    }


def _invoice(iid, number, customer, total, paid, due, status="sent"):
    return {"id": iid, "invoiceNumber": number, "invoiceType": "sales", "status": status, "customerId": f"c_{customer[:3]}",
            "customerName": customer, "grandTotal": total, "amountPaid": paid, "dueDate": _day(due), "items": []}


@pytest.fixture(autouse=True)
def facts():
    pending_actions.clear(CID, "s")
    return testkit.seed(
        [
            _product("salt1", "Tata Salt 1kg", {"Godown": 100, "Front": 20}, "Grocery", 20, 28, "Metro Wholesale"),
            _product("milk1", "Amul Milk 1L", {"Front": 6}, "Dairy", 50, 60, "Amul Distributors"),
            _product("butter1", "Amul Butter 500g", {"Front": 0}, "Dairy", 230, 275, "Amul Distributors"),
            _product("parle1", "Parle-G 800g", {"Front": 200}, "Snacks", 70, 85, "Metro Wholesale"),
        ],
        company_id=CID,
        invoices=[
            # Out of order on purpose: INV-7 fell due first.
            _invoice("i9", "INV-9", "Sharma Traders", 5000, 0, -3),
            _invoice("i7", "INV-7", "Sharma Traders", 9000, 1000, -30),
            _invoice("i8", "INV-8", "Sharma Traders", 700, 700, -20, "paid"),
            _invoice("i2", "INV-2", "Patel Stores", 4200, 0, 10),
        ],
        customers=[{"id": "c_Sha", "name": "Sharma Traders"}, {"id": "c_Pat", "name": "Patel Stores"},
                   {"id": "c_Meh", "name": "Mehta Mart"}],
    )


def outcome(facts, text):
    draft = actions.read(text, facts)
    assert draft is not None, f"not heard as an action: {text!r}"
    return draft, actions.settle(draft, facts)


def card(facts, text):
    draft, got = outcome(facts, text)
    assert isinstance(got, actions.Propose), got
    return draft.action.name, got


# ---------------------------------------------------------------------------
# Payments: the arithmetic a shopkeeper would check by hand
# ---------------------------------------------------------------------------

def test_a_payment_clears_the_oldest_invoice_first(facts):
    # Owes 8,000 on INV-7 and 5,000 on INV-9. Paying 10,000 clears INV-7 and
    # puts 2,000 on INV-9, leaving 3,000.
    name, got = card(facts, "Sharma paid 10000 by UPI")
    assert name == "record_payment"
    assert got.args["allocations"] == [
        {"invoice_id": "i7", "invoice_number": "INV-7", "amount": 8000.0},
        {"invoice_id": "i9", "invoice_number": "INV-9", "amount": 2000.0},
    ]
    assert got.args["method"] == "upi" and got.args["owed_after"] == 3000.0
    assert sum(a["amount"] for a in got.args["allocations"]) == got.args["amount"]


@pytest.mark.parametrize(
    "text, amount, invoices",
    [
        ("received 4200 from Patel Stores in cash", 4200, ["INV-2"]),
        ("Sharma ne 5000 diya", 5000, ["INV-7"]),
        ("Patel cleared everything", 4200, ["INV-2"]),
        ("record payment of 500 against INV-9", 500, ["INV-9"]),
        ("got 5k from Sharma", 5000, ["INV-7"]),
    ],
)
def test_payments_said_differently(facts, text, amount, invoices):
    _, got = card(facts, text)
    assert got.args["amount"] == amount
    assert [a["invoice_number"] for a in got.args["allocations"]] == invoices


def test_more_than_is_owed_is_questioned_not_recorded(facts):
    _, got = outcome(facts, "Sharma paid 20000")
    assert isinstance(got, actions.Ask) and got.slot == "amount"
    assert "13,000.00" in got.text and "20,000.00" in got.text


def test_nothing_owed_is_said_plainly(facts):
    _, got = outcome(facts, "remind Mehta to pay")
    assert isinstance(got, actions.Refuse) and "owes nothing" in got.text


# ---------------------------------------------------------------------------
# The rest of wave one
# ---------------------------------------------------------------------------

@pytest.mark.parametrize(
    "text, name, args",
    [
        ("add expense 500 for tea", "add_expense", {"amount": 500.0, "category": "other", "label": "Tea", "paid": True}),
        ("paid 12000 rent by bank transfer", "add_expense", {"amount": 12000.0, "category": "rent", "method": "bank"}),
        ("bijli ka kharcha 2200", "add_expense", {"amount": 2200.0, "category": "utilities"}),
        ("add customer Ravi Kumar 98765 43210", "add_customer", {"name": "Ravi Kumar", "phone": "9876543210"}),
        ("add Meena as a customer 9812345678", "add_customer", {"name": "Meena"}),
        ("add supplier Metro Foods 9820011111", "add_supplier", {"name": "Metro Foods", "phone": "9820011111"}),
        ("add a category called Frozen", "add_category", {"name": "Frozen"}),
        ("set credit limit of Sharma to 20000", "set_credit", {"customer_id": "c_Sha", "credit_limit": 20000.0}),
        ("stop credit for Sharma", "set_credit", {"credit_hold": True}),
        ("move Parle-G to the Grocery category", "set_category", {"category": "Grocery"}),
        ("set supplier of Amul Milk to Metro", "set_supplier", {"supplier": "Metro Wholesale"}),
        ("3 Amul Milk expired", "report_damage", {"quantity": 3, "location": "Front", "reason": "Expired"}),
        ("remind Sharma to pay", "remind_customer", {"total_due": 13000.0, "overdue_count": 2}),
    ],
)
def test_heard_right(facts, text, name, args):
    got_name, got = card(facts, text)
    assert got_name == name
    assert {k: got.args[k] for k in args} == args


@pytest.mark.parametrize(
    "text, changes",
    [
        ("set price of Tata Salt to 30", {"Tata Salt 1kg": (28, 30)}),
        ("Tata Salt ka daam 31 kar do", {"Tata Salt 1kg": (28, 31)}),
        ("increase price of Parle-G by 5", {"Parle-G 800g": (85, 90)}),
        ("reduce price of Parle-G to 80", {"Parle-G 800g": (85, 80)}),
        # 60 and 275, each 5% up.
        ("increase Dairy prices by 5%", {"Amul Milk 1L": (60, 63), "Amul Butter 500g": (275, 288.75)}),
    ],
)
def test_prices(facts, text, changes):
    _, got = card(facts, text)
    assert got.args["field"] == "sellingPrice"
    assert {c["name"]: (c["from"], c["to"]) for c in got.args["changes"]} == changes


def test_a_price_below_cost_is_flagged(facts):
    _, got = card(facts, "set price of Parle-G to 65")
    assert "at or below its cost" in got.warning
    assert "cost" not in card(facts, "set price of Parle-G to 90")[1].warning


def test_damage_asks_which_shelf_and_checks_the_count(facts):
    draft, got = outcome(facts, "2 Tata Salt damaged")
    assert got.slot == "location" and [o["name"] for o in got.options] == ["Godown", "Front"]
    draft = actions.resume(draft.to_pending(), "Front", facts)
    assert actions.settle(draft, facts).args["location"] == "Front"
    _, short = outcome(facts, "50 Amul Milk damaged")
    assert isinstance(short, actions.Ask) and "only **6**" in short.text


def test_a_bill_carries_its_items(facts):
    _, got = card(facts, "bill Sharma for 2 Amul Milk and 3 Tata Salt")
    assert got.args["customer"] == "Sharma Traders"
    assert [(i["product_id"], i["quantity"]) for i in got.args["items"]] == [("milk1", 2), ("salt1", 3)]
    assert "Not enough in stock" in card(facts, "bill Patel for 50 Amul Milk")[1].warning


@pytest.mark.parametrize(
    "text",
    [
        "how much has Sharma paid", "who paid today", "did Sharma pay", "what is the price of Tata Salt",
        "how do I add a customer", "which items expired", "total expenses this month", "low stock in Dairy",
        "if Sharma pays, how much is overdue",
        # These already have their own path.
        "add 5 units of Amul Milk", "order 10 Parle-G from Metro Wholesale", "increase stock of Tata Salt by 5",
        "move 5 Tata Salt to Front", "received 50 units of Tata Salt", "add new product Amul Cheese 20 pcs",
        # Money going the other way.
        "I paid Sharma 500",
    ],
)
def test_not_mistaken_for_an_action(facts, text):
    assert actions.read(text, facts) is None


# ---------------------------------------------------------------------------
# Through the pipeline
# ---------------------------------------------------------------------------

def say(text, permissions=("*",), capable=True):
    return asyncio.run(
        rag_pipeline.ainvoke(
            {"question": text, "company_id": CID, "session_id": "s", "history": [], "client_actions": capable,
             "facts": fact_store.get(CID, force=True), "permissions": set(permissions), "business_type": "retail_store"}
        )
    )


def test_one_question_at_a_time_then_a_card():
    assert "Who paid?" in say("record a payment")["generation"]
    asked = say("Sharma")
    assert "How much" in asked["generation"] and asked["clarification_options"][0]["name"] == "13,000.00"
    done = say("5k")
    action = done["pending_action"]
    assert (action["tool"], action["runs"], action["args"]["amount"]) == ("record_payment", "app", 5000.0)
    assert action["title"] == "Record 5,000.00 from Sharma Traders" and action["confirm_label"] == "Record payment"
    assert done["llm_calls"] == 0


def _with_suppliers(*names):
    """The same shop with suppliers saved who supply nothing yet."""
    return dataclasses.replace(fact_store.get(CID), supplier_names=["METRO WHOLESALE", *names]).index()


def test_a_supplier_added_today_can_be_chosen():
    facts = _with_suppliers("Fresh Farms")
    draft = actions.read("change supplier of Amul Milk to Fresh Farms", facts)
    assert draft.action.name == "set_supplier" and draft.slots["supplier"] == "Fresh Farms"
    asked = actions.settle(actions.read("change supplier of Amul Milk", facts), facts)
    offered = [(o["name"], o["note"]) for o in asked.options]
    assert ("Fresh Farms", "No products yet") in offered
    # One supplier, however its name was typed on the bill.
    assert [n for n, _ in offered if n.lower() == "metro wholesale"] == ["Metro Wholesale"]


def test_an_unknown_supplier_is_named_not_ignored():
    asked = say("change supplier of Amul Milk to Zed Foods")
    assert asked["generation"].startswith("**Zed Foods** isn't saved as a supplier.")
    assert say("Metro Wholesale")["pending_action"]["args"]["supplier"] == "Metro Wholesale"


def test_a_card_comes_alone():
    done = say("bill Sharma for 2 Amul Milk and 3 Tata Salt")
    assert done["pending_action"]["tool"] == "start_bill"
    assert not done.get("clarification_options"), "nothing left to pick once the card is up"


def test_make_it_changes_the_card():
    say("Sharma paid 5000")
    changed = say("make it 6000")["pending_action"]
    assert changed["args"]["amount"] == 6000.0 and changed["args"]["owed_after"] == 7000.0


def test_changing_the_subject_drops_the_question():
    say("record a payment")
    assert "Amul Milk" in say("low stock in Dairy")["generation"]
    assert not say("Sharma").get("pending_action")


def test_cancel():
    say("add expense 500 for tea")
    assert "cancel" in say("cancel")["generation"].lower()
    assert pending_actions.get(CID, "s") is None


def test_permission_is_checked_before_anything_is_asked():
    refused = say("Sharma paid 5000", permissions=("canViewInvoices",))
    assert "not allowed to record payments" in refused["generation"]
    assert not refused.get("pending_action")


def test_an_app_that_cannot_run_a_card_is_never_sent_one():
    old = say("Sharma paid 5000", capable=False)
    assert (old.get("pending_action") or {}).get("runs") != "app"


def test_stock_changes_come_as_the_same_card():
    action = say("add 5 units of Amul Milk")["pending_action"]
    assert action["title"] == "Add 5 to Amul Milk 1L"
    assert {"label": "Stock", "value": "6 → 11 pcs"} in action["fields"]
    assert action.get("runs") != "app"


# ---------------------------------------------------------------------------
# Next steps
# ---------------------------------------------------------------------------

def test_answers_offer_what_to_do_next():
    owed = {a["label"]: a for a in say("who owes me the most")["actions"]}
    assert owed["Remind Sharma Traders"]["prompt"] == "remind Sharma Traders to pay"
    assert "Record payment" in owed
    low = {a["label"] for a in say("what is low on stock")["actions"]}
    assert "Order what's needed" in low and "Reorder list" in low


def test_the_button_is_about_who_the_answer_named(facts):
    # Patel owes less but nothing of theirs is late; here they owe the most of all.
    testkit.seed(
        [_product("salt1", "Tata Salt 1kg", {"Godown": 100}, "Grocery", 20, 28, "Metro Wholesale")], company_id=CID,
        invoices=[_invoice("a", "INV-1", "Sharma Traders", 900, 0, -9), _invoice("b", "INV-2", "Patel Stores", 9000, 0, 10)],
        customers=[{"id": "1", "name": "Sharma Traders"}, {"id": "2", "name": "Patel Stores"}],
    )
    got = say("who owes me the most")
    assert got["generation"].startswith("**Sharma Traders** owes the most")
    assert got["actions"][0]["label"] == "Remind Sharma Traders"


def test_every_button_leads_somewhere(facts):
    for question in ("who owes me the most", "how much does Sharma owe me", "is Parle-G low on stock",
                     "is Amul Milk low on stock", "what is low on stock"):
        for step in say(question).get("actions") or []:
            if "prompt" in step:
                got = say(step["prompt"])
                assert got["response_kind"] in {"preview", "bulk_preview", "clarification"}, step
                say("cancel")


def test_buttons_respect_permissions():
    steps = say("is Parle-G low on stock", permissions=("canViewProducts",)).get("actions")
    assert not steps


def test_the_contract_with_the_app_is_current():
    out = subprocess.run([sys.executable, "tools/export_actions.py", "--check"], capture_output=True, text=True)
    assert out.returncode == 0, out.stderr
