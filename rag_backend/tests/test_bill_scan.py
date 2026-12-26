"""A supplier's bill, from the photo to the stock.

Google is not asked here: a stand-in answers, or what it really wrote about a few
made-up bills (`test_bill_replies.json`). What matters is what a shopkeeper would
feel: stock on the wrong product, two pieces for two boxes, a wrong price that
looks sure, another shop's goods, or a scan that wrote something.
"""

import base64
import json
import os

import pytest
import testkit
from fastapi import FastAPI
from fastapi.testclient import TestClient

import auth
import bill_match
import bill_reader
import bills
import model
import photos_api
from bill_sums import Bill, Row, check
from facts import ProductFact, fact_store

app = FastAPI()
app.include_router(photos_api.router)
client = TestClient(app)
CO, OTHER = testkit.TEST_COMPANY, "other_company"
H = testkit.headers()
JPEG = b"\xff\xd8\xff" + b"\x00" * 64
PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 64
PDF = b"%PDF-1.4\n" + b"0" * 32

with open(os.path.join(os.path.dirname(__file__), "bill_replies.json"), encoding="utf-8") as _file:
    RECORDED = json.load(_file)

SHOP = [
    {"id": "kk40", "barcode": "8901101998192", "name": "Kurkure Masala Munch 40g", "stock": 30, "cost_price": 7.6, "selling_price": 10, "unit": "pcs", "pack_unit": "box", "units_per_pack": 24, "location": "Shop"},
    {"id": "kk85", "barcode": "1002", "name": "Kurkure Masala Munch 85g", "stock": 5, "cost_price": 15.4, "selling_price": 20, "unit": "pcs"},
    {"id": "tea250", "barcode": "1003", "name": "Tata Tea Premium 250g", "stock": 9, "cost_price": 108, "selling_price": 130, "unit": "pcs"},
    {"id": "tea500", "barcode": "1004", "name": "Tata Tea Premium 500g", "stock": 4, "cost_price": 210, "selling_price": 255, "unit": "pcs"},
    {"id": "sugar", "barcode": "1005", "name": "Sugar Loose", "stock": 85, "cost_price": 40, "selling_price": 44, "unit": "kg", "pack_unit": "bag", "units_per_pack": 50},
    {"id": "dolo", "barcode": "1006", "name": "Dolo 650 Tablet", "stock": 60, "cost_price": 22.9, "selling_price": 30.91, "unit": "strip"},
    {"id": "vim", "barcode": "1007", "name": "Vim Dishwash Bar 200g", "stock": 40, "cost_price": 15.4, "selling_price": 20, "unit": "pcs"},
]


@pytest.fixture(autouse=True)
def _fresh():
    auth._hits.clear()
    bill_match.forget_all()
    bills._offline_commits.clear()
    testkit.seed(SHOP)
    yield
    model.stand_in(None)


class Google:
    """Answers for the model, and remembers what it was asked."""

    def __init__(self, *rows, names=(), again=None, **printed):
        self.bill = {"cols": [], "rows": list(rows), "supplier": "Om Sai Agencies", "number": "OSA-7", "date": "2026-12-19", "total": None, "problem": "none", **printed}
        self.again, self.names, self.asked = again, names, []
        model.stand_in(self)

    def __call__(self, purpose, system, parts, schema):
        self.asked.append((purpose, system, parts))
        if purpose == "bill":
            return json.dumps(self.bill)
        if purpose == "bill_again":
            if self.again is None:
                raise model.ModelError("timeout")
            return json.dumps({**self.bill, **self.again})
        return self.pick(parts[0]["text"])

    def pick(self, text):
        """[names] says which product a printed name is; anything else is not in the shop."""
        shop = {line.split(". ", 1)[1].split(" | ")[0]: int(line.split(".")[0]) for line in text.split("\n\n")[0].split("\n")[1:]}
        rows = []
        for line in text.split("\n\n")[1].split("\n")[1:]:
            number, printed = line.split(". ", 1)
            told = dict(self.names).get(printed.split(" | ")[0])
            name, sure, other = told if isinstance(told, tuple) else (told, True, None)
            rows.append({"row": int(number), "is": shop.get(name, 0), "sure": sure, "or": shop.get(other, 0)})
        return json.dumps({"rows": rows})

    def purposes(self):
        return [purpose for purpose, _, _ in self.asked]


def item(name, qty, rate, amount=None, **more):
    return {"n": name, "qty": qty, "rate": rate, "amount": round(qty * rate, 2) if amount is None and rate else amount, **more}


def scan(headers=H, files=(JPEG,), **body):
    sent = {"files": [{"data": base64.b64encode(f).decode()} for f in files], **body}
    return client.post("/api/bills/scan", json=sent, headers=headers)


def read(*rows, names=(), **printed):
    printed.setdefault("total", round(sum(r["amount"] or 0 for r in rows)))
    Google(*rows, names=names, **printed)
    reply = scan()
    assert reply.status_code == 200, reply.text
    return reply.json()


def line(*rows, **more):
    return read(*rows, **more)["lines"][0]


def stock_of(product_id, company_id=CO):
    product = fact_store.get(company_id, force=True).by_id(product_id)
    return None if product is None else product.quantity


def commit(lines, headers=H, **body):
    return client.post("/api/bills/commit", json={"supplier_name": "Om Sai Agencies", "bill_number": "OSA-7", "lines": lines, **body}, headers=headers)


# --- What Google really wrote -----------------------------------------------------------


def recorded(name):
    bill = next(b for b in RECORDED["bills"] if b["name"] == name)
    model.stand_in(lambda purpose, *_: bill["replies"][purpose])
    testkit.seed(RECORDED["shop"])
    reply = scan()
    assert reply.status_code == 200, reply.text
    return bill["want"], reply.json()


@pytest.mark.parametrize("name", ["boxes", "medicines", "hindi", "dealer"])
def test_a_clear_photo_is_right_in_every_row_and_nothing_is_marked(name):
    want, bill = recorded(name)
    assert bill["adds_up"] is True and bill["check_note"] == "The rows add up to the total of the bill."
    # "Cream" is in no name of this shop, so that one is a question, with the right product to choose.
    asked = {"BOURBON CREAM 100G"}
    for got, (printed, pid, pieces, cost) in zip(bill["lines"], want, strict=True):
        assert got["status"] == ("ambiguous" if printed in asked else "matched" if pid else "unmatched"), printed
        assert [c["product_id"] for c in got["candidates"]] == ([pid] if pid else []), printed
        assert got["qty"] == pieces and got["buy_rate"] == pytest.approx(cost, abs=0.02), printed
        assert not got["low_confidence_qty"] and not got["low_confidence_rate"], printed


@pytest.mark.parametrize("name", ["bad photo", "unreadable photo"])
def test_what_is_wrong_from_a_bad_photo_is_marked(name):
    want, bill = recorded(name)
    assert bill["adds_up"] is False and bill["check_note"].startswith("This photo is hard to read")
    for got, (printed, pid, pieces, cost) in zip(bill["lines"], want):
        assert got["matched_product"] is None or got["matched_product"]["product_id"] == pid
        assert got["qty"] == pieces or got["low_confidence_qty"], printed
        assert abs(got["buy_rate"] - cost) <= max(0.02, cost * 0.01) or got["low_confidence_rate"], printed


# --- Boxes and pieces, and what one costs ------------------------------------------------


KK = {"KURKURE MM 10/-": "Kurkure Masala Munch 40g"}


def test_two_boxes_are_forty_eight_pieces():
    got = line(item("KURKURE MM 10/-", 2, 182.4, unit="BOX"), names=KK)
    assert (got["qty"], got["unit"], got["buy_rate"]) == (48, "pcs", 7.6)
    assert (got["before_stock"], got["after_stock"]) == (30, 78)
    assert (got["said_qty"], got["said_unit"], got["amount"]) == (2, "BOX", 364.8)
    assert not got["low_confidence_qty"] and not got["low_confidence_rate"] and got["note"] == ""


@pytest.mark.parametrize("printed, qty, price, sure", [
    (item("KURKURE MM 10/-", 2, 182.4, unit="BOX", pack="1x24"), 48, 7.6, True),
    (item("KURKURE MM 10/-", 48, 7.6, unit="PCS"), 48, 7.6, True),
    (item("KURKURE MM 10/-", 2, 182.4, unit="BOX", free=1), 49, 7.44, False),        # one box free, or one piece? The price tells
    (item("KURKURE MM 10/-", 10, 182.4, unit="BOX", free=1), 264, 6.91, True),
    (item("KURKURE MM 10/-", 40, 7.6, unit="PCS", free=2), 42, 7.24, True),
    (item("KURKURE MM 10/-", 4, 91.2, unit="DOZ"), 48, 7.6, True),
    (item("KURKURE MM 10/-", 2, 7.6, 364.8, unit="Cs", pack="24"), 48, 7.6, True),   # boxes, at a price for one
    (item("KURKURE MM 10/-", 2, 7.6, 364.8, unit="Box"), 48, 7.6, True),             # and nobody says how many are in one
    (item("KURKURE MM 10/-", 1, 7.6, 273.6, unit="Cs", loose=12, pack="24"), 36, 7.6, True),
    (item("KURKURE MM 10/-", 2, 182.4), 48, 7.6, False),                             # no unit: the price tells
    (item("KURKURE MM 10/-", 2, 152.0, unit="BOX", pack="1x20"), 40, 7.6, False),    # not the shop's own box
    (item("KURKURE MM 10/-", 48, 9.6, unit="PCS"), 48, 9.6, True),                   # dearer than last time
    (item("KURKURE MM 10/-", 48, 12.6, unit="PCS"), 48, 12.6, False),                # too dear to be true
])
def test_pieces_and_price(printed, qty, price, sure):
    got = line(printed, names=KK)
    assert (got["qty"], got["buy_rate"]) == (qty, price), got["note"]
    assert (not got["low_confidence_qty"] and not got["low_confidence_rate"]) is sure, got["note"]


def test_what_is_said_about_a_box_of_unknown_size():
    dear = line(item("VIM BAR 200G", 1, 924.0, unit="BOX"), names={"VIM BAR 200G": "Vim Dishwash Bar 200g"})
    assert (dear["qty"], dear["buy_rate"]) == (60, 15.4) and dear["low_confidence_qty"]
    assert dear["note"] == "Going by the price, this is 60 pcs. Please check."
    new = line(item("GOOD KNIGHT COIL", 2, 540.0, unit="BOX"))
    assert (new["status"], new["qty"], new["unit"]) == ("unmatched", 2, "box") and new["low_confidence_qty"]
    assert new["note"] == "How many are in 1 box? The bill does not say."


def test_last_time_is_said_when_the_price_is_odd():
    got = line(item("KURKURE MM 10/-", 48, 12.6, unit="PCS"), names=KK)
    assert got["note"] == "You paid 7.60 last time. Please check."


@pytest.mark.parametrize("product, row, qty", [
    (ProductFact("s", "1", "Sugar Loose", unit="kg", cost_price=40), Row("SUGAR 50KG", qty=2, unit="BAG", rate=2000, amount=4000), 100),
    (ProductFact("s", "1", "Sugar Loose", unit="kg", cost_price=40), Row("Sugar", qty=1, unit="QTL", rate=4000, amount=4000), 100),
    (ProductFact("s", "1", "Poha 500g", unit="pcs", cost_price=29), Row("Poha", qty=10, unit="KG", rate=58, amount=580), 20),
    (ProductFact("s", "1", "Tata Salt 1kg", unit="pcs", cost_price=24.6), Row("Salt", qty=50, unit="KG", rate=24.6, amount=1230), 50),
    (ProductFact("s", "1", "Dolo 650", unit="tablet", cost_price=1.53), Row("DOLO 650", qty=10, pack="15'S", rate=22.9, amount=229), 150),
    (ProductFact("s", "1", "Dolo 650", unit="tablet", cost_price=1.53), Row("DOLO 650", qty=150, unit="TAB", rate=1.53, amount=229.5), 150),
    (ProductFact("s", "1", "Dolo 650", unit="strip", cost_price=22.9), Row("DOLO 650", qty=10, pack="15'S", rate=22.9, amount=229), 10),
    (ProductFact("s", "1", "Tiles", unit="box", cost_price=400), Row("Tiles", qty=6, unit="BOX", rate=400, amount=2400), 6),
    (ProductFact("s", "1", "Atta 10kg", unit="pcs", cost_price=452), Row("ATTA 10KG", qty=5, unit="BAG", rate=452, amount=2260), 5),
])
def test_other_units(product, row, qty):
    found = bills.into(check(Bill(rows=[row], total=row.amount)).rows[0], product, False)
    assert found.qty == qty and found.qty_sure and found.price_sure, found.note
    assert found.price == pytest.approx(row.amount / qty, abs=0.01)


def test_half_a_piece_is_a_question():
    found = bills.into(check(Bill(rows=[Row("Sugar", qty=2.5, unit="kg", rate=40, amount=100)], total=100)).rows[0], ProductFact("s", "1", "Sugar", unit="kg", cost_price=40), False)
    assert found.qty == 2.5 and not found.qty_sure and "whole kg" in found.note


def test_the_discount_is_off_the_price():
    got = line(item("KURKURE MM 10/-", 48, 7.6, 357.5, unit="PCS", off=2), names=KK)
    assert got["buy_rate"] == 7.45 and not got["low_confidence_rate"]


def test_free_goods_on_a_row_of_their_own_are_put_with_the_rest():
    got = read(item("KURKURE MASALA MUNCH 40G", 48, 7.6, unit="PCS"), item("KURKURE MASALA MUNCH 40G (FREE)", 2, 0, 0, unit="PCS"))
    assert len(got["lines"]) == 1 and got["adds_up"] is True
    assert (got["lines"][0]["qty"], got["lines"][0]["free_qty"], got["lines"][0]["buy_rate"]) == (50, 2, 7.3)


def test_something_else_given_free_stays_a_row():
    got = read(item("KURKURE MASALA MUNCH 40G", 48, 7.6, unit="PCS"), item("STEEL SPOON", 1, 0, 0, unit="PCS"))
    assert got["lines"][1]["qty"] == 1 and got["lines"][1]["buy_rate"] == 0 and got["lines"][1]["note"] == "Free goods."


# --- GST in the buying price -----------------------------------------------------------------


GST_UNDER = dict(gst=5)


@pytest.mark.parametrize("billing, price", [
    ({"costIncludesTax": True}, 7.98), ({"costIncludesTax": False}, 7.6), ({}, 7.6),
    ({"enableTax": False}, 7.98),                       # charges no GST, so gets none back
    ({"enableTax": False, "costIncludesTax": False}, 7.6), ({"costIncludesTax": "yes"}, 7.6),
])
def test_the_shop_says_if_gst_is_in_its_prices(monkeypatch, billing, price):
    monkeypatch.setattr(bills, "_billing", lambda _: billing)
    under = line(item("KURKURE MM 10/-", 48, 7.6, unit="PCS", gst=5), names=KK, igst=18.24, total=383)
    inside = line(item("KURKURE MM 10/-", 48, 7.6, 383.04, unit="PCS", gst=5), names=KK, igst=18.24, total=383)
    assert under["buy_rate"] == inside["buy_rate"] == price
    assert not under["low_confidence_rate"] and not inside["low_confidence_rate"]


def test_gst_inside_and_not_how_much_is_marked_only_where_it_matters(monkeypatch):
    slip = dict(names=KK, gst_inside=True)
    monkeypatch.setattr(bills, "_billing", lambda _: {"costIncludesTax": False})
    got = line(item("KURKURE MM 10/-", 48, 7.98, unit="PCS"), **slip)
    assert got["low_confidence_rate"] and not got["low_confidence_qty"]
    assert got["note"] == "GST is inside this price. The bill does not say how much."
    monkeypatch.setattr(bills, "_billing", lambda _: {"costIncludesTax": True})
    assert not line(item("KURKURE MM 10/-", 48, 7.98, unit="PCS"), **slip)["low_confidence_rate"]
    # Goods at 5 and at 18 percent, and one sum of GST under them all.
    got = line(item("KURKURE MM 10/-", 50, 7.6, unit="PCS"), item("SOAP", 10, 38.0), names=KK, igst=87.4, total=847)
    assert got["low_confidence_rate"] and got["note"] == "GST comes on top of this price. The bill does not say how much."


def test_the_products_own_gst_rate_is_used_when_the_bill_has_none(monkeypatch):
    # Not in the shop's facts yet. When it is, a slip with GST inside needs no asking.
    row = check(Bill(rows=[Row("Kurkure", qty=48, rate=7.98, amount=383.04)], total=383, inclusive=True)).rows[0]
    product = ProductFact("kk", "1", "Kurkure", cost_price=7.6)
    product.tax_rate = 5
    found = bills.into(row, product, False)
    assert found.price == 7.6 and found.price_sure and found.note == ""


# --- Which product it is ------------------------------------------------------------------------


def test_the_same_name_needs_no_model():
    google = Google(item("KURKURE MASALA MUNCH 85GM", 10, 15.4), item("TATA TEA PREMIUM 250 G", 5, 108.0), total=694)
    got = scan().json()["lines"]
    assert [r["matched_product"]["product_id"] for r in got] == ["kk85", "tea250"]
    assert google.purposes() == ["bill"]


def test_all_open_rows_are_one_question():
    google = Google(item("KURKURE MM 10/-", 48, 7.6), item("DOLO 650MG TAB", 10, 22.9), item("HARPIC 500ML", 2, 78.0), total=750,
                    names={"KURKURE MM 10/-": "Kurkure Masala Munch 40g"})
    got = scan().json()["lines"]
    assert [r["status"] for r in got] == ["matched", "matched", "unmatched"]
    assert google.purposes() == ["bill", "bill_names"]
    assert "Harpic" not in google.asked[1][2][0]["text"].split("BILL")[0]


@pytest.mark.parametrize("printed, picked, status", [
    (item("TATA TEA PREMIUM", 5, 108.0), "Tata Tea Premium 250g", "ambiguous"),              # two sizes, and it says none
    (item("TATA TEA PREMIUM", 5, 108.0, mrp=130), "Tata Tea Premium 250g", "matched"),       # the MRP tells which
    (item("TATA TEA PRM 100G", 5, 45.0), "Tata Tea Premium 250g", "unmatched"),              # another size, whatever the model says
    (item("KURKURE MM", 5, 45.0, mrp=50), "Kurkure Masala Munch 40g", "unmatched"),          # another MRP
    (item("KURKURE MSL MNCH 45G", 48, 7.6, mrp=10), "Kurkure Masala Munch 40g", "ambiguous"),  # nearly the size
    (item("WAGH BAKRI 250G", 5, 108.0), "Tata Tea Premium 250g", "ambiguous"),               # no word of it is explained
    (item("DOLO 500 TAB", 5, 15.0), "Dolo 650 Tablet", "unmatched"),                         # another strength
    (item("KURKURE MM", 48, 7.6), ("Kurkure Masala Munch 40g", False, "Kurkure Masala Munch 85g"), "ambiguous"),
    (item("KURKURE MM", 48, 7.6), "Something that is not in the list", "unmatched"),
])
def test_the_model_proposes_and_the_rest_decides(printed, picked, status):
    got = line(printed, names={printed["n"]: picked})
    assert got["status"] == status
    assert got["matched_product"] is None or status == "matched"
    assert len(got["candidates"]) <= 3


def test_each_choice_says_what_it_would_add():
    got = line(item("KURKURE MM", 2, 182.4, unit="BOX"), names={"KURKURE MM": ("Kurkure Masala Munch 40g", False, "Kurkure Masala Munch 85g")})
    small, large = got["candidates"][:2]
    assert (small["product_id"], small["qty"], small["buy_rate"]) == ("kk40", 48, 7.6)
    assert large["product_id"] == "kk85" and large["qty"] == 24 and "Going by the price" in large["note"]
    assert (got["qty"], got["before_stock"]) == (48, None)


def test_a_product_that_is_there_twice_is_a_question():
    testkit.seed(SHOP + [{"id": "vim2", "barcode": "1099", "name": "Vim Dishwash Bar 200g", "stock": 3, "cost_price": 15, "selling_price": 20}])
    got = line(item("VIM DISHWASH BAR 200G", 5, 15.4), names={"VIM DISHWASH BAR 200G": "Vim Dishwash Bar 200g"})
    assert got["status"] == "ambiguous" and {c["product_id"] for c in got["candidates"]} == {"vim", "vim2"}


def test_two_different_things_are_not_one_product():
    got = read(item("AZITHRAL 500 TAB", 5, 22.0), item("DOLO TAB", 5, 22.9), names={"AZITHRAL 500 TAB": "Dolo 650 Tablet", "DOLO TAB": "Dolo 650 Tablet"})["lines"]
    assert got[0]["status"] != "matched"


def test_a_barcode_finds_the_product_and_a_suppliers_own_code_does_not():
    assert line(item("KK SNACK", 48, 7.6, code="8901101998192"))["matched_product"]["product_id"] == "kk40"
    assert line(item("STEEL GLASS", 4, 80.0, code="1005"))["status"] == "unmatched"


def test_when_nobody_can_be_asked_the_owner_is():
    google = Google(item("KURKURE MM 10/-", 48, 7.6), item("HARPIC 500ML", 2, 78.0), total=521)
    google.pick = lambda _: (_ for _ in ()).throw(model.ModelError("timeout"))
    got = scan().json()["lines"]
    assert got[0]["status"] == "ambiguous" and got[0]["candidates"][0]["product_id"] == "kk40"
    assert got[1]["status"] == "unmatched"


def test_a_large_shop_sends_only_the_nearest_names():
    testkit.seed(SHOP + [{"id": f"x{n}", "barcode": f"x{n}", "name": f"Item {chr(97 + n % 26)}{chr(97 + n // 26)}q", "stock": 1} for n in range(300)])
    google = Google(item("KURKURE MM 10/-", 48, 7.6), total=365, names=KK)
    assert scan().json()["lines"][0]["matched_product"]["product_id"] == "kk40"
    assert len(google.asked[1][2][0]["text"].split("\n")) < 15


def test_a_large_shop_finds_hindi_names_too():
    testkit.seed(SHOP + [{"id": f"x{n}", "barcode": f"x{n}", "name": f"Item {chr(97 + n % 26)}{chr(97 + n // 26)}q", "stock": 1} for n in range(300)])
    got = line(item("चीनी (शक्कर)", 50, 40.0, unit="किलो"), names={"चीनी (शक्कर)": "Sugar Loose"})
    assert (got["status"], got["qty"], got["matched_product"]["product_id"]) == ("matched", 50, "sugar")


def test_another_shops_products_are_never_offered():
    testkit.seed([{"id": "r_beans", "barcode": "RIVAL-1", "name": "Rival Espresso Beans", "stock": 7, "cost_price": 9}], company_id=OTHER)
    google = Google(item("Rival Espresso Beans", 1, 9.0), total=9)
    assert scan().json()["lines"][0]["status"] == "unmatched"
    assert "Rival" not in google.asked[1][2][0]["text"].split("BILL")[0]


# --- What the owner matched before ----------------------------------------------------------------


def confirmed(name="KK SPCL 10/-", product="kk40", supplier="Om Sai Agencies", headers=H, **more):
    reply = commit([{"checked": True, "status": "matched", "product_id": product, "raw_name": name, "qty": 1, "buy_rate": 7.6}], headers=headers, supplier_name=supplier, **more)
    assert reply.status_code == 200, reply.text


def test_a_name_is_asked_once():
    assert line(item("KK SPCL 10/-", 48, 7.6))["status"] == "unmatched"
    confirmed()
    google = Google(item("KK SPCL 10/-", 48, 7.6), total=365, supplier="OM SAI AGENCIES")
    assert scan().json()["lines"][0]["matched_product"]["product_id"] == "kk40"
    assert google.purposes() == ["bill"]


def test_the_last_choice_counts():
    confirmed()
    confirmed(product="kk85")
    assert line(item("KK SPCL", 48, 15.4))["status"] == "unmatched"       # without the price in it, it is another name
    assert line(item("KK SPCL 10/-", 48, 15.4))["matched_product"]["product_id"] == "kk85"


def test_names_belong_to_one_supplier():
    confirmed()
    assert line(item("KK SPCL 10/-", 48, 7.6), supplier="Gupta Traders")["status"] == "unmatched"


def test_names_never_cross_from_one_shop_to_another():
    testkit.seed(SHOP, company_id=OTHER)
    confirmed()
    Google(item("KK SPCL 10/-", 48, 7.6), total=365)
    assert scan(headers=testkit.headers(OTHER)).json()["lines"][0]["status"] == "unmatched"


def test_the_printed_supplier_counts_when_the_owner_wrote_another():
    confirmed(supplier="Sai uncle", printed_supplier="Om Sai Agencies")
    assert line(item("KK SPCL 10/-", 48, 7.6))["status"] == "matched"


def test_a_product_that_is_gone_is_not_remembered():
    confirmed()
    testkit.seed([p for p in SHOP if p["id"] != "kk40"])
    assert line(item("KK SPCL 10/-", 48, 7.6))["status"] == "unmatched"


def test_a_known_name_at_another_mrp_is_asked():
    confirmed(name="KK SPCL")
    got = line(item("KK SPCL", 48, 38.0, mrp=50))
    assert got["status"] == "ambiguous" and got["candidates"][0]["product_id"] == "kk40"


def test_only_names_that_differ_are_kept_and_the_oldest_go(monkeypatch):
    monkeypatch.setattr(bill_match, "MOST_NAMES", 3)
    confirmed(name="Kurkure Masala Munch 40g")
    assert bill_match.remembered(None, CO) == []
    for n in range(5):
        confirmed(name=f"KK {n}")
    kept = bill_match.remembered(None, CO)
    assert [k["name"] for k in kept] == ["kk 2", "kk 3", "kk 4"]
    assert all(set(k) == {"from", "name", "product"} for k in kept)


def test_names_of_a_delivery_the_app_put_in_are_learned():
    """The app writes the stock itself; the next bill of this supplier still needs no choosing."""
    said = {"supplier": "Om Sai Agencies", "names": [
        {"printed": "KK MM 40", "product_id": "kk40"},
        {"printed": "Sugar Loose", "product_id": "sugar"},            # called the same here
        {"printed": "Something", "product_id": "of_another_shop"},
    ]}
    assert client.post("/api/bills/names", json=said, headers=H).json() == {"kept": 1}
    kept = bill_match.remembered(None, CO)
    assert [(k["name"], k["product"]) for k in kept] == [(bill_match.key_of("KK MM 40"), "kk40")]
    assert bill_match.remembered(None, OTHER) == []


def test_nothing_is_remembered_from_a_scan_or_a_refused_bill():
    line(item("KK SPCL 10/-", 48, 7.6), names={"KK SPCL 10/-": "Kurkure Masala Munch 40g"})
    commit([{"checked": True, "status": "matched", "product_id": "kk40", "raw_name": "KK SPCL", "qty": 1.5, "buy_rate": 7.6}])
    assert bill_match.remembered(None, CO) == []


# --- The same bill twice ------------------------------------------------------------------------------


def test_a_bill_that_was_added_already_is_told():
    assert read(item("KK", 1, 5.0))["already_added"] is None
    confirmed(idempotency_key="bill_key_0001")
    got = read(item("KK", 1, 5.0), number="osa 7", supplier="OM SAI AGENCIES")
    assert got["already_added"] and len(got["already_added"]) == 10


@pytest.mark.parametrize("printed", [dict(number="OSA-8"), dict(supplier="Gupta Traders"), dict(number="")])
def test_another_bill_is_not_that_bill(printed):
    confirmed(idempotency_key="bill_key_0001")
    assert read(item("KK", 1, 5.0), **printed)["already_added"] is None


def test_a_bill_that_failed_was_not_added():
    commit([{"checked": True, "status": "matched", "product_id": "gone", "raw_name": "KK", "qty": 1, "buy_rate": 1}], idempotency_key="bill_key_0002")
    assert read(item("KK", 1, 5.0))["already_added"] is None


def test_the_owner_decides_about_a_second_time():
    confirmed(idempotency_key="bill_key_0001")
    confirmed(idempotency_key="bill_key_0002")
    assert stock_of("kk40") == 32
    confirmed(idempotency_key="bill_key_0002")        # the same tap, sent again
    assert stock_of("kk40") == 32


# --- When the sums do not fit ----------------------------------------------------------------------------


def test_the_stronger_model_is_told_what_does_not_fit_and_only_then_asked():
    good = [item("KURKURE MM 10/-", 48, 7.6), item("DOLO 650", 10, 22.9)]
    google = Google(good[0], item("DOLO 650", 10, 25.9), total=594, names=KK, again={"rows": good})
    got = scan().json()
    assert google.purposes() == ["bill", "bill_again", "bill_names"]
    told = google.asked[1][2][-1]["text"]
    assert "The rows come to 623.80." in told and "594" not in told
    assert got["adds_up"] is True and got["lines"][1]["buy_rate"] == 22.9
    google = Google(*good, total=594, names=KK)
    scan()
    assert "bill_again" not in google.purposes()


def test_a_worse_second_reading_is_not_taken():
    Google(item("KURKURE MM 10/-", 48, 7.6), item("DOLO 650", 10, 25.9), total=594, names=KK, again={"rows": [item("DOLO 650", 1, 2.0)]})
    got = scan().json()
    assert len(got["lines"]) == 2 and got["adds_up"] is False
    assert all(r["low_confidence_qty"] and r["low_confidence_rate"] for r in got["lines"])


def test_only_the_row_that_two_readers_saw_differently_is_marked():
    rows = [item("KURKURE MASALA MUNCH 40G", 48, 7.6), item("TATA TEA PREMIUM 250G", 5, 108.0), item("DOLO 650", 10, 25.9)]
    Google(*rows, total=1134, again={"rows": [*rows[:2], item("DOLO 650", 10, 28.9)]})
    got = scan().json()
    assert got["adds_up"] is False and [r["low_confidence_qty"] for r in got["lines"]] == [False, False, True]


def test_when_the_second_look_fails_the_first_is_still_there():
    Google(item("DOLO 650", 10, 25.9), total=594)
    got = scan().json()
    assert got["adds_up"] is False and got["lines"][0]["low_confidence_rate"]
    assert got["check_note"] == "The rows come to 259, but by the total they should come to 594. A row may be missing or wrong."


def test_a_corrected_number_is_there_and_marked():
    got = line(item("DOLO 650", 16, 22.9, 229.0), item("SUGAR", 50, 40.0), total=2229)
    assert got["qty"] == 10 and got["low_confidence_qty"] and got["note"] == "We worked out 10 from the amount. Please check."


def test_no_total_to_check_with():
    got = read(item("DOLO 650", 10, 22.9), total=None)
    assert got["adds_up"] is None and got["lines"][0]["low_confidence_qty"] and "no total" in got["check_note"]


# --- Pages and files ----------------------------------------------------------------------------------------


def test_several_pages_are_one_bill():
    google = Google(item("DOLO 650", 10, 22.9), total=229)
    assert scan(files=[JPEG, PNG, JPEG]).json()["pages"] == 3
    parts = google.asked[0][2]
    assert [p.get("text") for p in parts[::2]] == ["Page 1:", "Page 2:", "Page 3:"]
    assert [p["inlineData"]["mimeType"] for p in parts[1::2]] == ["image/jpeg", "image/png", "image/jpeg"]


def test_multipart_with_one_file_and_with_more():
    google = Google(item("DOLO 650", 10, 22.9), total=229)
    one = client.post("/api/bills/scan", files={"file": ("bill.jpg", JPEG, "image/jpeg")}, headers=H)
    many = client.post("/api/bills/scan", files=[("file", ("a.jpg", JPEG, "image/jpeg")), ("file", ("b.pdf", PDF, "application/pdf"))], headers=H)
    assert one.status_code == many.status_code == 200
    assert one.json()["pages"] == 1 and many.json()["pages"] == 2
    assert len(google.asked[-1][2]) == 4


def test_what_older_apps_send_still_works():
    Google(item("DOLO 650", 10, 22.9), total=229)
    old = client.post("/api/bills/scan", json={"file_base64": "data:image/jpeg;base64," + base64.b64encode(JPEG).decode(), "mime_type": "image/jpeg", "filename": "bill.jpg"}, headers=H).json()
    got = old["lines"][0]
    # Every field an app from before December 2026 reads, and in the product's own unit.
    assert {"line_id", "raw_name", "qty", "unit", "buy_rate", "confidence", "qty_confidence", "rate_confidence", "low_confidence_qty", "low_confidence_rate",
            "status", "matched_product", "candidates", "new_item", "before_stock", "after_stock", "checked"} <= set(got)
    assert {"supplier_name", "bill_number", "bill_date", "total_amount", "line_count", "lines", "mime_type", "wrote"} <= set(old)
    assert old["line_count"] == 1 and old["mime_type"] == "image/jpeg" and old["total_amount"] == 229


@pytest.mark.parametrize("files, status, code", [
    ([], 400, "empty_file"), ([b""], 400, "empty_file"), ([b"not a bill"], 415, "unsupported_type"), ([b"GIF89a" + b"0" * 20], 415, "unsupported_type"),
    ([JPEG] * 7, 400, "too_many_files"), ([JPEG, b"text"], 415, "unsupported_type"), ([PDF + b"/Encrypt"], 422, "locked_pdf"),
    ([b"\xff\xd8\xff" + b"x" * bill_reader.MAX_UPLOAD_BYTES], 413, "file_too_large"),
])
def test_files_that_cannot_be_read_never_reach_google(files, status, code):
    google = Google()
    reply = scan(files=files)
    assert (reply.status_code, reply.json()["detail"]["error"]) == (status, code) and google.asked == []


def test_more_refusals():
    google = Google()
    post = lambda **sent: client.post("/api/bills/scan", headers=H, **sent)
    assert post(data={"file": "not a file"}).status_code == 400
    assert post(files=[("file", (f"{n}.jpg", JPEG, "image/jpeg")) for n in range(9)]).json()["detail"]["error"] == "too_many_files"
    assert post(content=b"{").json()["detail"]["error"] == "invalid_body"
    assert post(json={"file_base64": "%%%"}).json()["detail"]["error"] == "invalid_base64"
    assert post(json={"mime_type": "image/jpeg"}).json()["detail"]["error"] == "empty_file"
    assert post(json={"file_base64": base64.b64encode(JPEG).decode(), "mime_type": "application/pdf"}).json()["detail"]["error"] == "mime_mismatch"
    # What a photo is called does not matter: a JPEG named .png is a photo.
    Google(item("DOLO 650", 10, 22.9), total=229)
    assert post(json={"file_base64": base64.b64encode(JPEG).decode(), "mime_type": "image/png"}).status_code == 200
    assert google.asked == []


def test_too_much_together(monkeypatch):
    monkeypatch.setattr(bill_reader, "MAX_TOTAL_BYTES", 100)
    Google()
    assert scan(files=[JPEG, JPEG]).json()["detail"]["error"] == "file_too_large"


@pytest.mark.parametrize("problem, words", [("not_a_bill", "does not look like a supplier's bill"), ("blurry", "blurry"), ("dark", "too dark"), ("none", "could not be read")])
def test_no_rows_is_said_in_words_that_help(problem, words):
    Google(problem=problem)
    reply = scan()
    assert reply.status_code == 422 and words in reply.json()["detail"]["message"] and reply.json()["detail"]["error"] == "unreadable"


@pytest.mark.parametrize("trouble, status, code", [("timeout", 504, "ocr_timeout"), ("rate_limited", 429, "rate_limited"), ("unavailable", 503, "model_unavailable"), ("unreadable", 422, "unreadable")])
def test_when_google_does_not_answer(trouble, status, code):
    def broken(*_):
        raise model.ModelError(trouble)

    model.stand_in(broken)
    reply = scan()
    assert (reply.status_code, reply.json()["detail"]["error"]) == (status, code)


def test_a_reply_full_of_nonsense_does_no_harm():
    Google({"n": "Dolo 650", "qty": "ten", "rate": True, "amount": -4}, {"n": ""}, "x", None, item("DOLO 650", 10, 22.9), total=229, date=7, gst_inside="no", supplier=None)
    got = scan().json()
    assert [r["raw_name"] for r in got["lines"]] == ["Dolo 650", "DOLO 650"]
    assert got["lines"][0]["qty"] == 0 and got["lines"][0]["low_confidence_qty"] and got["supplier_name"] == ""


def test_dates():
    assert bill_reader.day_of("18-12-2026") == bill_reader.day_of("18/12/26") == bill_reader.day_of("2026-12-18") == bill_reader.day_of("18 Dec 2026") == "2026-12-18"
    assert bill_reader.day_of("Tuesday") == "Tuesday" and bill_reader.day_of("45/45/2026") == "45/45/2026"
    assert bill_reader.expiry_of("08/28") == bill_reader.expiry_of("AUG-2028") == bill_reader.expiry_of("08-2028") == "2028-08"
    assert bill_reader.expiry_of("15/08/2028") == "2028-08-15" and bill_reader.expiry_of("soon") == "" and bill_reader.expiry_of("13/28") == ""


# --- Who may, and what is written ------------------------------------------------------------------------------


def test_scanning_never_writes():
    before = {p["id"]: stock_of(p["id"]) for p in SHOP}
    got = read(item("KURKURE MM 10/-", 2, 182.4, unit="BOX"), item("NEW THING", 5, 10.0), names=KK)
    assert got["wrote"] is False and {p["id"]: stock_of(p["id"]) for p in SHOP} == before
    assert len(fact_store.get(CO, force=True).products) == len(SHOP) and not bills._offline_commits


@pytest.mark.parametrize("path, permission", [("/api/bills/scan", "canStockIn"), ("/api/bills/commit", "canStockIn"), ("/api/bills/names", "canStockIn"), ("/api/products/scan", "canAddProducts"), ("/api/products/scan/allowance", "canAddProducts")])
def test_every_route_asks_for_its_permission(monkeypatch, path, permission):
    asked = []
    monkeypatch.setattr(auth, "_OFFLINE", False)
    monkeypatch.setattr(auth, "_verify", lambda _: "helper")
    monkeypatch.setattr(auth, "_is_blocked", lambda _: False)
    monkeypatch.setattr(auth, "_is_member", lambda *_: True)
    monkeypatch.setattr(auth, "_company_status", lambda _: "active")
    monkeypatch.setattr(auth, "_permissions_for", lambda *_: asked.append(1) or {"canViewProducts": True})
    send = client.get if path.endswith("allowance") else client.post
    refused = send(path, headers={**H, "Authorization": "Bearer t"})
    assert refused.status_code == 403 and refused.json()["detail"]["permission"] == permission and asked
    assert send(path, headers=H).status_code == 401


def test_what_a_scan_proposes_can_be_added_as_it_is():
    got = read(item("KURKURE MM 10/-", 2, 182.4, unit="BOX"), item("HARPIC 500ML", 3, 78.0, unit="PCS"), names=KK)
    lines = [{**r, "product_id": (r["matched_product"] or {}).get("product_id"), "create_new": r["status"] == "unmatched", "name": r["raw_name"]} for r in got["lines"]]
    reply = commit([{k: line[k] for k in ("line_id", "checked", "status", "product_id", "create_new", "name", "raw_name", "qty", "unit", "buy_rate")} for line in lines])
    assert reply.status_code == 200 and reply.json()["added"] == 2
    assert stock_of("kk40") == 78 and fact_store.get(CO, force=True).by_id("kk40").cost_price == 7.6
    assert next(p for p in fact_store.get(CO).products if p.name == "HARPIC 500ML").quantity == 3


def test_an_open_choice_blocks_the_whole_bill():
    refused = commit([{"checked": True, "status": "ambiguous", "raw_name": "KK", "qty": 5, "buy_rate": 12}])
    assert refused.status_code == 400 and refused.json()["detail"]["error"] == "unresolved_ambiguous"


def test_rows_that_are_not_ticked_are_left_out():
    commit([{"checked": True, "status": "matched", "product_id": "dolo", "qty": 10, "buy_rate": 23}, {"checked": False, "status": "matched", "product_id": "vim", "qty": 99, "buy_rate": 1}])
    assert (stock_of("dolo"), stock_of("vim")) == (70, 40)


def test_another_shops_product_cannot_be_added_to():
    testkit.seed([{"id": "r_beans", "barcode": "RIVAL-1", "name": "Rival Espresso Beans", "stock": 7}], company_id=OTHER)
    refused = commit([{"checked": True, "status": "matched", "product_id": "r_beans", "qty": 5, "buy_rate": 1}])
    assert refused.status_code == 400 and refused.json()["detail"]["error"] == "unknown_product"
    assert stock_of("r_beans", OTHER) == 7


def test_limits_of_a_commit():
    one = {"product_id": "dolo", "qty": 1, "buy_rate": 1.0}
    failed = lambda **body: bills.commit_bill(CO, body).get("error")
    assert failed(lines=[one], idempotency_key="bad!") == "invalid_idempotency_key"
    assert failed(lines=[{**one, "qty": 1.5}]) == "invalid_qty"
    assert failed(lines=[{**one, "buy_rate": float("nan")}]) == failed(lines=[{**one, "buy_rate": -5.0}]) == "invalid_rate"
    assert failed(lines=[one] * (bills.MAX_BILL_LINES + 1)) == "too_many_lines"
    assert failed(lines=[]) == "no_lines"
    assert stock_of("dolo") == 60


def test_a_role_that_may_not_create_or_change_prices():
    refused = bills.commit_bill(CO, {"lines": [{"create_new": True, "name": "New", "qty": 1, "buy_rate": 1}]}, can_add_products=False)
    assert refused["error"] == "permission_denied"
    bills.commit_bill(CO, {"lines": [{"product_id": "dolo", "qty": 1, "buy_rate": 99.0}]}, can_edit_products=False)
    assert fact_store.get(CO, force=True).by_id("dolo").cost_price == 22.9


# --- In the database ------------------------------------------------------------------------------------------


class Doc:
    """Just enough of a Firestore document, collection, query and transaction."""

    def __init__(self, db, path):
        self.db, self.path, self.id = db, path, path.rsplit("/", 1)[-1]

    def get(self, transaction=None):
        data = self.db.docs.get(self.path)
        return type("Snap", (), {"exists": data is not None, "id": self.id, "to_dict": lambda _: None if data is None else dict(data)})()

    def set(self, data, merge=False):
        self.db.docs[self.path] = {**(self.db.docs.get(self.path, {}) if merge else {}), **data}

    def collection(self, name):
        return Docs(self.db, f"{self.path}/{name}")


class Docs:
    def __init__(self, db, path, wanted=None):
        self.db, self.path, self.wanted = db, path, wanted

    def document(self, name=None):
        self.db.made += 1
        return Doc(self.db, f"{self.path}/{name or f'new{self.db.made}'}")

    def where(self, filter):
        assert filter.op_string == "in" and len(filter.value) <= 30
        return Docs(self.db, self.path, filter)

    def limit(self, _):
        return self

    def stream(self):
        for path, data in list(self.db.docs.items()):
            if path.rsplit("/", 1)[0] == self.path and (self.wanted is None or data.get(self.wanted.field_path) in self.wanted.value):
                yield Doc(self.db, path).get()


class Database:
    _max_attempts, _read_only, _id = 1, False, b"1"

    def __init__(self, **docs):
        self.docs, self.made = docs, 0

    def collection(self, name):
        return Docs(self, name)

    def transaction(self):
        return self

    def set(self, ref, data, merge=False):
        ref.set(data, merge)

    def update(self, ref, data):
        ref.set(data, True)

    def _begin(self, retry_id=None): ...
    def _commit(self): ...
    def _clean_up(self): ...
    def _rollback(self): ...


@pytest.fixture
def database(monkeypatch):
    here = f"companies/{CO}"
    found = Database(**{here: {"settings": {"billing": {"costIncludesTax": True, "taxId": "27ABJPJ7710K1ZQ"}}}, f"{here}/products/kk40": {"quantity": 30, "costPrice": 7.6, "locationQuantities": {"Shop": 30}}})
    monkeypatch.setattr(bills, "_firestore_client", lambda: found)
    return found


def test_a_bill_goes_into_the_database_and_its_names_with_it(database):
    here = f"companies/{CO}"
    confirmed(idempotency_key="bill_key_0001", printed_supplier="M/s Om Sai Agencies")
    assert database.docs[f"{here}/products/kk40"]["quantity"] == 31 and database.docs[f"{here}/products/kk40"]["locationQuantities"] == {"Shop": 31}
    assert database.docs[f"{here}/ai_usage/bill_names"] == {"names": [{"from": "om sai agencies", "name": "kk spcl 10", "product": "kk40"}]}
    added = database.docs[f"{here}/bill_commits/bill_key_0001"]
    assert (added["status"], added["bill_number"], added["printed_supplier"]) == ("completed", "OSA-7", "M/s Om Sai Agencies")

    got = read(item("KK SPCL 10/-", 48, 7.6, gst=5), igst=18.24, total=383, gstin="27ABJPJ7710K1ZQ")
    assert got["lines"][0]["matched_product"]["product_id"] == "kk40"
    assert got["already_added"] == added["created_at"].astimezone(bills._IST).date().isoformat()
    assert got["gst_in_price"] is True and got["lines"][0]["buy_rate"] == 7.98
    assert got["supplier_gstin"] == ""            # that was the shop's own number, not the supplier's


def test_a_scan_only_reads(database):
    before = json.dumps(database.docs, default=str)
    read(item("KK SPCL 10/-", 48, 7.6), item("NEW THING", 5, 10.0))
    assert json.dumps(database.docs, default=str) == before


def test_a_database_that_does_not_answer_costs_a_question_and_not_the_bill(monkeypatch):
    class Broken:
        def collection(self, _):
            raise ConnectionError("no network")

    monkeypatch.setattr(bills, "_firestore_client", Broken)
    got = read(item("KURKURE MASALA MUNCH 40G", 48, 7.6))
    assert got["lines"][0]["status"] == "matched" and got["already_added"] is None
    bill_match.remember(Broken(), CO, "Om Sai", [("KK", "kk40")])         # and nothing is raised
