"""Overdue collections, expiring batches, dead stock and margin killers."""

import sys
from datetime import datetime, timedelta, timezone

sys.path.insert(0, ".")

import testkit  # sets OFFLINE_MODE

import deterministic
from facts import DEFAULT_TZ, derive_invoice_fact, fact_store, invoice_outstanding
from graph import rag_pipeline
import asyncio

CID = testkit.TEST_COMPANY
OTHER = "other_shop"

_failures = []


def check(label, actual, expected):
    ok = actual == expected
    if not ok:
        _failures.append(f"{label}: expected {expected!r}, got {actual!r}")
    print(f"  {'PASS' if ok else 'FAIL'}  {label}: {actual!r}")


def contains(label, haystack, needle):
    ok = needle.lower() in (haystack or "").lower()
    if not ok:
        _failures.append(f"{label}: {needle!r} missing")
    print(f"  {'PASS' if ok else 'FAIL'}  {label}")


def excludes(label, haystack, needle):
    ok = needle.lower() not in (haystack or "").lower()
    if not ok:
        _failures.append(f"{label}: {needle!r} leaked")
    print(f"  {'PASS' if ok else 'FAIL'}  {label}")


def iso(days):
    # By the Indian calendar, as days overdue are counted. By UTC this was a day
    # out from midnight to 5:30 am.
    return (datetime.now(DEFAULT_TZ) + timedelta(days=days)).date().isoformat()


def ask(question, company_id=CID):
    return asyncio.run(
        rag_pipeline.ainvoke(
            {
                "question": question,
                "retries": 0,
                "history": [],
                "company_id": company_id,
                "business_type": "retail_store",
                "session_id": "shopkeeper",
                "permissions": {"*"},
                "facts": fact_store.get(company_id, force=True),
            }
        )
    )


print("\n== Invoice outstanding matches the app ==")
check(
    "partial payment",
    invoice_outstanding(
        {"status": "sent", "grandTotal": 15000, "amountPaid": 2500, "creditedAmount": 0}
    ),
    12500.0,
)
check(
    "draft owes nothing",
    invoice_outstanding({"status": "draft", "grandTotal": 999, "amountPaid": 0}),
    0.0,
)
inv = derive_invoice_fact(
    {
        "id": "i1",
        "invoiceNumber": "INV-1",
        "invoiceType": "sales",
        "status": "sent",
        "customerName": "Sharma Traders",
        "grandTotal": 100,
        "amountPaid": 0,
        "dueDate": iso(-4),
    }
)
check("four days overdue", inv.days_overdue(), 4)
check("sales invoice is overdue", inv.is_overdue(), True)


print("\n== Day window parser ==")
check("default expiry", deterministic.parse_day_window("show expiring batches", 30), 30)
check("next 7 days", deterministic.parse_day_window("expiring in the next 7 days", 30), 7)
check("hinglish 15 din", deterministic.parse_day_window("agle 15 din mein expire", 30), 15)
check("60 din dead stock", deterministic.parse_day_window("60 din se nahi bika", 90), 60)
check("this week", deterministic.parse_day_window("what expires this week", 30), 7)


print("\n== Overdue collections ==")
facts = testkit.seed(
    customers=[
        {"id": "c_sharma", "name": "Sharma Traders"},
        {"id": "c_patel", "name": "Patel Stores"},
    ],
    invoices=[
        {
            "id": "inv_1042",
            "invoiceNumber": "INV-1042",
            "invoiceType": "sales",
            "status": "overdue",
            "customerId": "c_sharma",
            "customerName": "Sharma Traders",
            "grandTotal": 15000.00,
            "amountPaid": 2500.00,
            "dueDate": iso(-18),
        },
        {
            "id": "inv_1043",
            "invoiceNumber": "INV-1043",
            "invoiceType": "sales",
            "status": "sent",
            "customerId": "c_patel",
            "grandTotal": 4200.50,
            "amountPaid": 0,
            "dueDate": iso(-5),
        },
        {
            "id": "inv_paid",
            "invoiceNumber": "INV-PAID",
            "invoiceType": "sales",
            "status": "paid",
            "customerId": "c_patel",
            "customerName": "Patel Stores",
            "grandTotal": 800,
            "amountPaid": 800,
            "dueDate": iso(-9),
        },
    ],
)
check("two overdue parties", len(facts.overdue_parties()), 2)
check("overdue total", facts.total_overdue(), 16700.50)
check("customer name filled from customers", facts.invoices[1].customer_name, "Patel Stores")

english = deterministic.answer("Which customers have overdue payments today?", facts, CID)
contains("names Sharma", english.text, "Sharma Traders")
contains("names Patel", english.text, "Patel Stores")
contains("quotes Sharma outstanding", english.text, "12,500.00")
contains("quotes total", english.text, "16,700.50")
contains("quotes invoice", english.text, "INV-1042")
excludes("paid invoice stays out", english.text, "INV-PAID")

hinglish = deterministic.answer("Aaj kis customer ka payment due hai?", facts, CID)
contains("Hinglish overdue lead", hinglish.text, "overdue")
contains("Hinglish names Sharma", hinglish.text, "Sharma Traders")

empty = testkit.seed()
missing = deterministic.answer("kis party ka paisa baki hai?", empty, CID)
contains("admits missing receivables", missing.text, "invoice")
excludes("does not invent Sharma", missing.text, "Sharma")

clear = testkit.seed(
    invoices=[
        {
            "id": "inv_ok",
            "invoiceNumber": "INV-OK",
            "invoiceType": "sales",
            "status": "paid",
            "customerName": "Clear Co",
            "grandTotal": 100,
            "amountPaid": 100,
            "dueDate": iso(-2),
        }
    ]
)
none_due = deterministic.answer("Show top overdue parties", clear, CID)
contains("says none overdue", none_due.text, "Nobody is late")


print("\n== Tenant isolation for receivables ==")
testkit.seed(
    company_id=CID,
    invoices=[
        {
            "id": "a1",
            "invoiceNumber": "ACME-INV",
            "invoiceType": "sales",
            "status": "overdue",
            "customerName": "Acme Party",
            "grandTotal": 500,
            "amountPaid": 0,
            "dueDate": iso(-3),
        }
    ],
)
testkit.seed(
    company_id=OTHER,
    invoices=[
        {
            "id": "r1",
            "invoiceNumber": "RIVAL-INV",
            "invoiceType": "sales",
            "status": "overdue",
            "customerName": "Rival Party",
            "grandTotal": 700,
            "amountPaid": 0,
            "dueDate": iso(-3),
        }
    ],
)
acme = deterministic.answer(
    "Which customers have overdue payments today?", fact_store.get(CID, force=True), CID
)
rival = deterministic.answer(
    "Which customers have overdue payments today?",
    fact_store.get(OTHER, force=True),
    OTHER,
)
contains("acme sees acme party", acme.text, "Acme Party")
excludes("acme never sees rival", acme.text, "Rival Party")
contains("rival sees rival party", rival.text, "Rival Party")
excludes("rival never sees acme", rival.text, "Acme Party")


print("\n== Expiring batches and day windows ==")
pharmacy = testkit.seed(
    batches=[
        {
            "id": "b1",
            "productId": "p_apples",
            "productName": "Fresh Apples (kg)",
            "batchNumber": "APL-1",
            "expiryDate": iso(10),
            "quantity": 6,
            "status": "active",
        },
        {
            "id": "b2",
            "productId": "p_milk",
            "productName": "Organic Whole Milk 1L",
            "batchNumber": "MLK-9",
            "expiryDate": iso(90),
            "quantity": 8,
            "status": "active",
        },
        {
            "id": "b3",
            "productId": "p_water",
            "productName": "Sparkling Water Pack of 12",
            "batchNumber": "WTR-2",
            "expiryDate": iso(20),
            "quantity": 12,
            "status": "active",
        },
    ]
)
check("two batches inside 30 days", len(pharmacy.expiring_soon(30)), 2)
check("none inside 7 days", len(pharmacy.expiring_soon(7)), 0)
thirty = deterministic.answer("What stock is expiring in the next 30 days?", pharmacy, CID)
contains("30-day window names apples", thirty.text, "Fresh Apples")
contains("30-day window names APL-1", thirty.text, "APL-1")
excludes("90-day batch stays out of 30", thirty.text, "MLK-9")
seven = deterministic.answer("What stock is expiring in the next 7 days?", pharmacy, CID)
excludes("7-day window hides APL-1", seven.text, "APL-1")
hinglish_exp = deterministic.answer(
    "Agle 30 din mein kaunsa stock expire ho raha hai?", pharmacy, CID
)
contains("Hinglish expiry names batch", hinglish_exp.text, "APL-1")
no_batches = testkit.seed()
honest = deterministic.answer("kaunse batch expire hone wale hain?", no_batches, CID)
contains("honest when no batches", honest.text, "batch record")


print("\n== Dead stock windows and missing history ==")
movers = testkit.seed(
    transactions=[
        {
            "productId": "p_apples",
            "type": "stock_out",
            "quantity": 2,
            "date": (datetime.now(timezone.utc) - timedelta(days=3)).isoformat(),
        },
        {
            "productId": "p_milk",
            "type": "stock_out",
            "quantity": 1,
            "date": (datetime.now(timezone.utc) - timedelta(days=3)).isoformat(),
        },
        {
            "productId": "p_water",
            "type": "stock_out",
            "quantity": 4,
            "date": (datetime.now(timezone.utc) - timedelta(days=40)).isoformat(),
        },
    ]
)
check("history is reliable with movement", movers.history_is_reliable, True)
dead60 = deterministic.answer("What stock hasn't sold in 60 days?", movers, CID)
contains("60-day dead stock names laptops", dead60.text, "Pro Laptops")
excludes("recent seller is not dead", dead60.text, "Fresh Apples")
dead30 = deterministic.answer("What stock hasn't sold in 30 days?", movers, CID)
contains("30-day window includes water", dead30.text, "Sparkling Water")
sparse = testkit.seed()
admit = deterministic.answer("Kaunsa stock 60 din se nahi bika?", sparse, CID)
contains("admits missing history", admit.text, "nahi bata sakti")
excludes("does not invent dead laptops", admit.text, "Pro Laptops")


print("\n== Low-margin items ==")
margins = testkit.seed(
    [
        *testkit.DEFAULT_PRODUCTS,
        {
            "id": "p_syrup",
            "barcode": "89010005",
            "name": "Thin Margin Syrup",
            "stock": 40,
            "min_threshold": 10,
            "category": "Pharmacy",
            "cost_price": 9.20,
            "selling_price": 10.00,
        },
        {
            "id": "p_mystery",
            "barcode": "89010006",
            "name": "Mystery Widget",
            "stock": 4,
            "min_threshold": 2,
            "cost_price": 0,
            "selling_price": 9.00,
        },
    ]
)
low = deterministic.answer("Show low-margin items", margins, CID)
contains("names thin syrup", low.text, "Thin Margin Syrup")
contains("quotes rupee margin", low.text, "0.80")
contains("quotes margin percent", low.text, "8.0%")
contains("flags missing cost", low.text, "Mystery Widget")
hinglish_m = deterministic.answer("Low-margin items batao", margins, CID)
contains("Hinglish margin names syrup", hinglish_m.text, "Thin Margin Syrup")


print("\n== Graph stays deterministic and read-only ==")
testkit.seed(
    invoices=[
        {
            "id": "inv_1042",
            "invoiceNumber": "INV-1042",
            "invoiceType": "sales",
            "status": "overdue",
            "customerName": "Sharma Traders",
            "grandTotal": 15000.00,
            "amountPaid": 2500.00,
            "dueDate": iso(-18),
        }
    ]
)
state = ask("Which customers have overdue payments today?")
check("overdue answered without a model", state.get("answered_by"), "deterministic")
check("overdue spent no model call", state.get("llm_calls", 0), 0)
check("overdue wrote nothing", state.get("executed_actions") or [], [])
contains("graph overdue names Sharma", state.get("generation"), "Sharma Traders")


print("\n" + "=" * 60)
if _failures:
    print(f"{len(_failures)} FAILURE(S):")
    for f in _failures:
        print(" -", f)
    sys.exit(1)
print("All shopkeeper workflow tests passed.")
