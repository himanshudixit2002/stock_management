"""How a shop is read out of the database: its own documents only, not twice, and nothing invented when it fails.

Nine tenths of a shop are bills and moves that never change again, so they are kept for half an
hour. Whatever did change in that time has to be seen all the same.
"""

import copy
import dataclasses
import random
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta

import facts as fact_layer
import pytest
from conftest import SHOP, Talk, ago, bill, customers, ist, moved, saved, sold, words_of
from facts import FactStore, InventoryFacts, fact_store


@pytest.fixture
def shop(cloud):
    cloud.open(
        SHOP, saved("Tea", 50, 100, 60), saved("Salt", 30, 20, 15), customers=customers("Asha", "Dev", "Ravi"),
        invoices=[
            bill(sold("tea", 1, 100, 60), days=1, to="Asha"), bill(sold("tea", 2, 100, 60), days=9, to="Asha", paid=50), bill(sold("salt", 5, 20, 15), days=20, to="Ravi", paid=0),
            # Two years old, and still not paid.
            bill(sold("tea", 7, 100, 60), days=700, to="Dev", paid=0),
        ],
        transactions=[moved("tea", 2, days=d) for d in range(1, 40)],
        company={"settings": {"locations": ["Shop"], "billing": {"currencySymbol": "₹"}}},
    )
    return cloud


def read_again(kept=True):
    """The shop as it is now. Without [kept], nothing of the last half hour is used."""
    if not kept:
        fact_store._past.clear()
    return fact_store.get(SHOP, force=True)


def told(facts):
    """All that can be said about a shop, whichever way it was read."""
    return {
        "products": sorted((dataclasses.asdict(p) for p in facts.products), key=lambda p: p["id"]),
        "bills": sorted((dataclasses.asdict(i) for i in facts.invoices), key=lambda i: i["id"]),
        "loose": sorted((dataclasses.asdict(ln) for ln in facts.loose_sales), key=lambda ln: (ln["at"], ln["product_id"], ln["units"])),
        "arrivals": sorted(map(dataclasses.astuple, facts.arrivals)), "customers": facts.customers,
    }


# ---------------------------------------------------------------------------
# What is read
# ---------------------------------------------------------------------------


def test_a_shop_is_read_from_its_own_documents_and_no_others(shop):
    shop.open("next_door", saved("Gold", 5, 99999), invoices=[bill(sold("gold", 1, 99999), to="Secret", paid=0)])
    facts = fact_store.get(SHOP)
    assert {p.name for p in facts.products} == {"Tea", "Salt"} and facts.customer_names == ["Asha", "Dev", "Ravi"]
    # And from what is said to every shop: what is switched off.
    theirs = [path for path in shop.looked_at if path != "publicConfig/platform"]
    assert theirs and all(path == f"companies/{SHOP}" or path.startswith(f"companies/{SHOP}/") for path in theirs)


def test_a_bill_nobody_paid_is_owed_however_old_it_is(shop):
    assert "₹950" in words_of(Talk()("who owes me money"))          # 150 + 100 + 700


def test_a_bill_that_only_knows_an_id_gets_its_name(shop):
    shop.put(SHOP, "invoices", {**bill(sold("tea", 3, 100), to="Asha", paid=0), "customerName": ""})
    assert "₹450" in words_of(Talk()("asha ka udhaar"))


# Was wrong once. facts read the stock moves of four months, and answers._came_in says 'in the last 13 months no Tea arrived' for when='all'. Goods without a bill are told right: '(in the last 4 months)'
def test_what_was_not_looked_at_is_not_said_to_be_missing(shop):
    """A hundred tea came five months ago."""
    shop.put(SHOP, "transactions", moved("tea", 100, days=150, kind="stock_in"))
    for when in ("all", "this_year"):
        said = words_of(Talk()("when did tea come in the last time", read={"do": "look", "about": "came_in", "things": [{"name": "Tea"}], "when": when}))
        assert "13 months" not in said and "this year" not in said or "4 months" in said, said


# Was wrong once. answers._not_selling writes 'never' under 'last sold' for whatever did not sell in the four months it has read. The mug sold five months ago
def test_not_sold_lately_is_not_never_sold(shop):
    shop.put(SHOP, "products", saved("Mug", 9, 90, 60))
    shop.put(SHOP, "transactions", moved("mug", 3, days=150))
    reply = Talk()("what is not selling")
    assert "Mug" in reply["answer"] and "never" not in reply["answer"].lower()


def test_a_shop_is_read_once_for_many_questions(shop):
    talk = Talk()
    talk("tea kitna hai")
    looked = len(shop.looked_at)
    for line in ("salt kitna hai", "who owes me money", "sales today"):
        talk(line)
    assert [p for p in shop.looked_at[looked:] if "ai_" not in p] == []


def test_a_change_in_the_app_is_seen_a_minute_later(shop, monkeypatch):
    """The app writes past the server. Nobody waits half an hour to see it."""
    assert fact_store.get(SHOP).by_id("tea").quantity == 50
    shop.docs[f"companies/{SHOP}/products/tea"].update(quantity=11, sellingPrice=120)
    later = time.time() + fact_store.ttl + 1
    monkeypatch.setattr(fact_layer.time, "time", lambda: later)
    tea = fact_store.get(SHOP).by_id("tea")
    assert (tea.quantity, tea.selling_price) == (11, 120) and fact_store.ttl <= 120


ODD = [
    {"id": "nothing"}, {"id": "words", "name": "Words", "quantity": "12", "sellingPrice": "45.50", "costPrice": "abc", "locationQuantities": {"Shop": "12"}},
    {"id": "none", "name": None, "quantity": None, "sellingPrice": None, "locationQuantities": None, "createdAt": None, "lowStockThreshold": None, "unitsPerPack": 0},
    {"id": "below", "name": "Below", "quantity": -4, "heldQuantity": -2, "locationQuantities": {"Shop": -4}}, {"id": "nan", "name": "Nan", "quantity": float("nan"), "sellingPrice": float("inf")},
]


def test_one_strange_document_does_not_close_the_shop(shop):
    """Imports, old versions and hands in the database leave all kinds of things."""
    shop.put(SHOP, "products", *ODD)
    shop.put(SHOP, "invoices", {"id": "x1", "invoiceDate": ago(1)}, {"id": "x2", "invoiceDate": ago(1), "invoiceType": "sales", "status": "sent", "items": None, "payments": None, "grandTotal": "250"},
             {"id": "x3", "invoiceDate": ago(1), "status": "paid", "items": ["what", None, {"quantity": "2", "unitPrice": "10"}], "payments": ["cash", {"date": None, "amount": 5}]})
    shop.put(SHOP, "transactions", {"id": "t1", "date": ago(1)}, {"id": "t2", "date": ago(1), "productId": "tea", "type": None, "quantity": None})
    shop.put(SHOP, "purchaseOrders", {"id": "o1", "status": "sent", "items": None}, {"id": "o2", "status": "sent", "items": [{"productId": "tea"}]})
    shop.put(SHOP, "batches", {"id": "b1", "quantity": 5, "expiryDate": "soon"})
    fact_store.bump(SHOP)
    talk = Talk()
    for line in ("tea kitna hai", "words kitna hai", "kya kam hai", "who owes me money", "sales today", "what is my stock worth", "what is expiring soon", "show all products", "best sellers"):
        reply = talk(line)
        assert reply["answer"] and "nan" not in reply["answer"].lower().replace("nan ", "").replace("**nan**", ""), (line, reply["answer"])
    assert "12" in words_of(talk("words kitna hai"))


def test_a_shop_without_settings_is_a_shop(cloud):
    cloud.put(SHOP, "products", saved("Tea", 50))
    assert "50" in words_of(Talk()("tea kitna hai"))


# ---------------------------------------------------------------------------
# When the database does not answer
# ---------------------------------------------------------------------------


def test_bills_that_cannot_be_read_are_said_to_be_missing(shop):
    shop.broken = {"invoices"}
    talk = Talk()
    for line in ("who owes me money", "sales today", "best sellers"):
        said = words_of(talk(line))
        assert "can't open your bills" in said or "khul nahi rahe" in said, said
    assert "50" in words_of(talk("tea kitna hai")), "the stock is there all the same"


# Was wrong once. facts._build: when the products cannot be read the shop has none, and keeps none for a minute. 'Your list is empty. Say add a product, or film your shelves', to somebody with 500
@pytest.mark.parametrize("line", ["how many products do i have", "hello", "kya kam hai", "what is my stock worth", "show all products", "what should i order"])
def test_products_that_cannot_be_read_are_not_an_empty_shop(shop, line):
    shop.broken = {"products"}
    said = Talk()(line)["answer"].lower()
    assert not any(w in said for w in ("empty", "khaali", "**0**", "koi product nahi", "nothing to buy", "add a product", "jodte hain", "film your", "video")), said


def test_after_trouble_it_is_read_again(shop, monkeypatch):
    shop.broken = {"invoices"}
    assert not fact_store.get(SHOP).bills_loaded
    shop.broken = set()
    later = time.time() + fact_store.ttl + 1
    monkeypatch.setattr(fact_layer.time, "time", lambda: later)
    assert fact_store.get(SHOP).bills_loaded and "₹950" in words_of(Talk()("who owes me money"))


def test_a_half_read_shop_is_not_kept_for_the_next_half_hour(shop):
    shop.broken = {"transactions"}
    fact_store.get(SHOP)
    shop.broken = set()
    assert told(read_again()) == told(read_again(kept=False))


def test_expenses_are_read_when_somebody_asks(shop):
    shop.put(SHOP, "expenses", {"id": "e1", "category": "rent", "amount": 8000, "expenseDate": ago(0), "status": "paid"})
    talk = Talk()
    talk("tea kitna hai")
    assert not any("expenses" in p for p in shop.looked_at)
    assert "₹8,000" in words_of(talk("is mahine kitna kharcha hua"))


# ---------------------------------------------------------------------------
# Reading only what is new
# ---------------------------------------------------------------------------


def nothing(shop):
    pass


def paid(shop):
    """The old bill of Ravi is paid today."""
    for doc in shop.rows(SHOP, "invoices").values():
        if doc["customerName"] == "Ravi":
            doc.update(status="paid", amountPaid=doc["grandTotal"], updatedAt=ago(0), payments=[{"id": "p", "amount": doc["grandTotal"], "date": ago(0), "method": "upi"}])


def paid_without_a_word(shop):
    """The same from an app that writes no ``updatedAt``."""
    for doc in shop.rows(SHOP, "invoices").values():
        if doc["customerName"] == "Ravi":
            doc.update(status="paid", amountPaid=doc["grandTotal"])


def cancelled(shop):
    next(d for d in shop.rows(SHOP, "invoices").values() if d["customerName"] == "Ravi").update(status="cancelled")


def deleted(shop):
    path = next(p for p, d in shop.docs.items() if "/invoices/" in p and d["customerName"] == "Ravi")
    del shop.docs[path]


def written_later(shop):
    """A phone without internet sends the sale of ten days ago, and a bill is dated back."""
    shop.put(SHOP, "invoices", bill(sold("salt", 9, 20, 15), days=10, updatedAt=ago(0)))
    shop.put(SHOP, "transactions", moved("salt", 4, days=2))


def edited(shop):
    """A paid bill of twenty days ago gets another line."""
    doc = next(d for d in shop.rows(SHOP, "invoices").values() if d["customerName"] == "Asha" and d["status"] == "paid")
    doc.update(items=[*doc["items"], sold("salt", 1, 20, 15)], grandTotal=doc["grandTotal"] + 20, updatedAt=ago(0))


def returned(shop):
    ravi = next(p.rsplit("/", 1)[1] for p, d in shop.docs.items() if "/invoices/" in p and d["customerName"] == "Ravi")
    shop.put(SHOP, "invoices", bill(sold("salt", 2, 20, 15), invoiceType="creditNote", linkedSalesOrderId=ravi))


def sold_and_renamed(shop):
    shop.put(SHOP, "transactions", moved("tea", 6, days=0), moved("tea", 6, days=0, kind="stock_in", reason="Undo"))
    shop.docs[f"companies/{SHOP}/products/tea"].update(name="Red Tea", quantity=3, costPrice=70)
    shop.put(SHOP, "customers", {"id": "c_new", "name": "Meena"})


@pytest.mark.parametrize("change", [nothing, paid, paid_without_a_word, cancelled, deleted, written_later, edited, returned, sold_and_renamed], ids=lambda f: f.__name__)
def test_what_changed_meanwhile_is_seen(shop, change):
    fact_store.get(SHOP)
    assert SHOP in fact_store._past
    change(shop)
    looked = len(shop.looked_at)
    quick = told(read_again())
    assert not any(ln.startswith(f"companies/{SHOP}/transactions/") for ln in shop.looked_at[looked:])
    assert quick == told(read_again(kept=False))


def test_whatever_changes_the_quick_way_says_the_same(cloud, monkeypatch):
    """Forty shops, changed by chance, read both ways."""
    luck, start = random.Random(11), fact_layer._now()
    monkeypatch.setattr(fact_layer, "_now", lambda: now[0])
    for n in range(40):
        now = [start]
        people = ["", "Asha", "Ravi"]
        bills = [bill(sold(luck.choice(["tea", "salt"]), luck.randint(1, 9), 10, 6), days=luck.uniform(0, 60), to=luck.choice(people), paid=luck.choice([None, 0, 5])) for _ in range(30)]
        cloud.open(SHOP, saved("Tea", 50), saved("Salt", 30), customers=customers("Asha", "Ravi"), invoices=bills, transactions=[moved(luck.choice(["tea", "salt"]), luck.randint(1, 5), days=luck.uniform(0, 100)) for _ in range(60)])
        fact_store._past.clear()
        read_again()
        for step in range(3):
            now[0] += timedelta(minutes=luck.randint(1, 9))
            for path in luck.sample([p for p in cloud.docs if f"{SHOP}/invoices/" in p], 5):
                doc = cloud.docs[path]
                what = luck.choice(["pay", "part", "cancel", "new", "move"])
                if what == "pay":
                    doc.update(status="paid", amountPaid=doc["grandTotal"], updatedAt=now[0])
                elif what == "part" and doc["status"] == "sent":
                    doc.update(status="partiallyPaid", amountPaid=1, updatedAt=now[0])
                elif what == "cancel":
                    doc.update(status="cancelled", updatedAt=now[0])
                elif what == "new":
                    cloud.put(SHOP, "invoices", bill(sold("tea", 2, 10, 6), at=now[0] - timedelta(days=luck.uniform(0, 30)), updatedAt=now[0]))
                else:
                    cloud.put(SHOP, "transactions", moved("tea", 3, at=now[0] - timedelta(days=luck.uniform(0, 2.9))))
            quick = told(read_again())
            whole = copy.deepcopy(fact_store._past)
            assert quick == told(read_again(kept=False)), (n, step)
            fact_store._past = whole
        for path in [p for p in cloud.docs if SHOP in p]:
            del cloud.docs[path]


def test_after_half_an_hour_everything_is_read_again(shop, clock):
    fact_store.get(SHOP)
    began = fact_store._past[SHOP].at
    clock(began + timedelta(seconds=fact_layer.PAST_SECONDS + 60))
    read_again()
    assert fact_store._past[SHOP].at > began


def test_only_a_few_shops_are_kept_that_long(cloud):
    for n in range(fact_layer.MOST_PASTS + 3):
        cloud.open(f"shop{n}", saved("Tea"))
        fact_store.get(f"shop{n}")
    assert len(fact_store._past) == fact_layer.MOST_PASTS and f"shop{n}" in fact_store._past and "shop0" not in fact_store._past


# ---------------------------------------------------------------------------
# One reading for all who ask at once
# ---------------------------------------------------------------------------


class Counted(FactStore):
    """A store whose readings are counted, and can be held open."""

    def __init__(self, during=lambda store, shop: time.sleep(0.03), ttl=60.0):
        super().__init__(ttl_seconds=ttl)
        self.built, self.during = [], during

    def _build(self, company_id, version):
        self.built.append(company_id)
        self.during(self, company_id)
        return InventoryFacts(company_id=company_id, version=version, generated_at=time.time()).index()


def test_people_who_arrive_together_share_one_reading():
    store = Counted()
    with ThreadPoolExecutor(8) as pool:
        got = list(pool.map(lambda _: store.get("big"), range(8)))
    assert store.built == ["big"] and all(facts is got[0] for facts in got)


def test_one_shop_does_not_wait_for_another():
    both = threading.Barrier(2, timeout=5)                      # each reading waits for the other to begin
    store = Counted(during=lambda *_: both.wait())
    with ThreadPoolExecutor(2) as pool:
        list(pool.map(store.get, ["a", "b"]))
    assert sorted(store.built) == ["a", "b"]


def test_who_wants_it_fresh_gets_no_reading_from_before():
    started, finish = threading.Event(), threading.Event()

    def during(store, _):
        started.set()
        if len(store.built) == 1:
            finish.wait(5)

    store = Counted(during=during)
    with ThreadPoolExecutor(2) as pool:
        first = pool.submit(store.get, "shop")
        assert started.wait(5)
        forced = pool.submit(store.get, "shop", True)
        time.sleep(0.03)
        finish.set()
        assert forced.result() is not first.result()
    assert len(store.built) == 2


def test_what_was_changed_during_a_reading_is_seen_by_the_next_who_asks():
    store = Counted(during=lambda s, shop: s.bump(shop) if len(s.built) == 1 else None)
    store.get("shop")
    assert store.get("shop").version == 1 and len(store.built) == 2


def test_a_shop_nobody_asks_about_is_not_kept_in_memory():
    store = Counted(during=lambda *_: None, ttl=0.02)
    store.get("morning")
    time.sleep(0.03)
    store.get("evening")
    assert list(store._cache) == ["evening"]


def test_what_a_product_is_counted_in(cloud):
    """``baseUnit`` is what the app writes now, ``unit`` what older versions wrote."""
    cloud.open(SHOP, saved("Tile", 500, unit="box", baseUnit="pcs", packUnit="box", unitsPerPack=10), saved("Loose Rice", 50, unit="kg", baseUnit=None))
    facts = fact_store.get(SHOP)
    assert [(p.unit, p.has_pack) for p in (facts.by_id("tile"), facts.by_id("loose_rice"))] == [("pcs", True), ("kg", False)]


@pytest.mark.parametrize("reason, vendor, counts", [
    ("", "", True), ("Sold", "", True), ("SO #a1b2c3", "", True), ("Sold", "v1", True), ("Given to Sharma ji, was kept aside", "", True),
    ("Cancelled PO #a1b2c3", "", False), ("Cancelled BILL #44", "", False), ("Supplier Return #a1b2c3", "", False), ("Assembly build — Gift hamper", "", False),
    ("Used in job work JW-7", "", False), ("Service job SJ-12", "", False), ("Used in the shop", "", False), ("Given free, 25 Dec", "", False),
    ("Back to the supplier", "", False), ("", "v1", False),
])
def test_only_goods_somebody_bought_count_as_sold(reason, vendor, counts):
    move = fact_layer.Move(ist(2026, 12, 24), "cup", "Cup", "stock_out", 3, -3, reason, unit_cost=5.0, vendor_id=vendor)
    lines = fact_layer.loose_sales_from([move], set(), {"cup": 20.0})
    assert [ln.paid for ln in lines] == ([60.0] if counts else [])
