"""Supplier bill OCR: scan never writes; commit is tenant-scoped.

Gemini is mocked. The assertions that matter are the ones a shopkeeper would
feel: a scan that silently added stock, a match against another tenant's
catalog, or a commit that landed on the wrong SKU.
"""

import base64
import sys

import testkit
from fastapi.testclient import TestClient

import bill_ocr
import main
from facts import fact_store

client = TestClient(main.app)
CO = testkit.TEST_COMPANY
H = testkit.headers()
OTHER = "other_company"

_failures = []

# Tiny valid JPEG header so type sniffing accepts the payload without a real photo.
FAKE_JPEG = b"\xff\xd8\xff" + b"\x00" * 64
FAKE_PDF = b"%PDF-1.4\n" + b"0" * 32
B64 = base64.b64encode(FAKE_JPEG).decode("ascii")


def check(label, ok, detail=""):
    if not ok:
        _failures.append(f"{label} {detail}")
    print(f"  {'PASS' if ok else 'FAIL'}  {label}" + (f"  -- {detail}" if detail else ""))


def stock_of(barcode, company_id=CO):
    product = fact_store.get(company_id, force=True).by_barcode(barcode)
    return None if product is None else product.quantity


def mock_extract(_data, _mime):
    return {
        "supplier_name": "Metro Cash",
        "bill_number": "INV-1042",
        "bill_date": "2026-12-20",
        "total_amount": 186.5,
        "readable": True,
        "line_items": [
            {
                "raw_name": "Fresh Apples (kg)",
                "qty": 10,
                "unit": "kg",
                "buy_rate": 1.4,
                "confidence": 0.94,
                "qty_confidence": 0.93,
                "rate_confidence": 0.91,
            },
            {
                "raw_name": "Cannula",
                "qty": 5,
                "unit": "pcs",
                "buy_rate": 12,
                "confidence": 0.8,
                "qty_confidence": 0.55,
                "rate_confidence": 0.9,
            },
            {
                "raw_name": "Unknown Masala 200g",
                "qty": 3,
                "unit": "pcs",
                "buy_rate": 40,
                "confidence": 0.88,
                "qty_confidence": 0.9,
                "rate_confidence": 0.4,
            },
        ],
    }


print("\n== Scan matches, flags ambiguity, and never writes ==")
testkit.seed(
    [
        {
            "id": "p_apples",
            "barcode": "89010001",
            "name": "Fresh Apples (kg)",
            "stock": 15,
            "min_threshold": 50,
            "category": "Produce",
            "cost_price": 1.20,
            "selling_price": 2.50,
        },
        {
            "id": "c18",
            "barcode": "1001",
            "name": "Cannula 18G",
            "stock": 100,
            "min_threshold": 10,
            "category": "Medical",
            "cost_price": 8.0,
            "selling_price": 15.0,
        },
        {
            "id": "c20",
            "barcode": "1002",
            "name": "Cannula 20G",
            "stock": 80,
            "min_threshold": 10,
            "category": "Medical",
            "cost_price": 8.0,
            "selling_price": 15.0,
        },
    ]
)
bill_ocr.set_extractor(mock_extract)
before = {b: stock_of(b) for b in ("89010001", "1001", "1002")}
res = client.post(
    "/api/bills/scan",
    json={"file_base64": B64, "mime_type": "image/jpeg", "filename": "bill.jpg"},
    headers=H,
)
check("scan is 200", res.status_code == 200, res.text[:200])
body = res.json() if res.status_code == 200 else {}
check("scan reports it did not write", body.get("wrote") is False)
check("supplier extracted", body.get("supplier_name") == "Metro Cash", body.get("supplier_name"))
check("three lines", body.get("line_count") == 3, body.get("line_count"))
lines = {row["raw_name"]: row for row in body.get("lines") or []}
matched = lines.get("Fresh Apples (kg)") or {}
check("apples matched", matched.get("status") == "matched", matched.get("status"))
check("before stock is live", matched.get("before_stock") == 15, matched.get("before_stock"))
check("after preview is 25", matched.get("after_stock") == 25, matched.get("after_stock"))
amb = lines.get("Cannula") or {}
check("cannula is ambiguous", amb.get("status") == "ambiguous", amb.get("status"))
check("2-3 candidates", 2 <= len(amb.get("candidates") or []) <= 3, len(amb.get("candidates") or []))
check("low qty confidence flagged", amb.get("low_confidence_qty") is True)
unk = lines.get("Unknown Masala 200g") or {}
check("unknown is unmatched", unk.get("status") == "unmatched", unk.get("status"))
check("new_item prefilled", (unk.get("new_item") or {}).get("name") == "Unknown Masala 200g")
check("low rate confidence flagged", unk.get("low_confidence_rate") is True)
after = {b: stock_of(b) for b in ("89010001", "1001", "1002")}
check("scan left apples stock untouched", after["89010001"] == before["89010001"], after)
check("scan left cannula stock untouched", after["1001"] == before["1001"] and after["1002"] == before["1002"])

print("\n== Unreadable and invalid uploads fail clearly ==")
bill_ocr.set_extractor(lambda *_: {"readable": False, "unreadable_reason": "Photo is too blurry to read."})
blur = client.post("/api/bills/scan", json={"file_base64": B64, "mime_type": "image/jpeg"}, headers=H)
check("blurry is 422", blur.status_code == 422, blur.status_code)
check("blurry message is clear", "blurry" in str(blur.json()).lower(), blur.text[:160])

empty = client.post("/api/bills/scan", json={"file_base64": "", "mime_type": "image/jpeg"}, headers=H)
check("empty payload rejected", empty.status_code in (400, 422), empty.status_code)

txt = client.post(
    "/api/bills/scan",
    json={
        "file_base64": base64.b64encode(b"not a bill").decode("ascii"),
        "mime_type": "text/plain",
        "filename": "notes.txt",
    },
    headers=H,
)
check("unsupported type rejected", txt.status_code == 415, txt.status_code)

huge = client.post(
    "/api/bills/scan",
    json={
        "file_base64": base64.b64encode(b"\xff\xd8\xff" + b"x" * (bill_ocr.MAX_UPLOAD_BYTES + 10)).decode("ascii"),
        "mime_type": "image/jpeg",
    },
    headers=H,
)
check("oversize rejected", huge.status_code == 413, huge.status_code)

print("\n== PDF uploads are accepted ==")
bill_ocr.set_extractor(mock_extract)
pdf = client.post(
    "/api/bills/scan",
    json={
        "file_base64": base64.b64encode(FAKE_PDF).decode("ascii"),
        "mime_type": "application/pdf",
        "filename": "bill.pdf",
    },
    headers=H,
)
check("pdf scan is 200", pdf.status_code == 200, pdf.text[:160])

print("\n== Commit is tenant-scoped and updates stock ==")
testkit.seed(
    [
        {
            "id": "p_apples",
            "barcode": "89010001",
            "name": "Fresh Apples (kg)",
            "stock": 15,
            "min_threshold": 50,
            "category": "Produce",
            "cost_price": 1.20,
            "selling_price": 2.50,
        }
    ]
)
testkit.seed(
    [
        {
            "id": "r_beans",
            "barcode": "RIVAL-1",
            "name": "Rival Espresso Beans",
            "stock": 7,
            "min_threshold": 5,
            "category": "Beverages",
            "cost_price": 9.0,
            "selling_price": 12.0,
        }
    ],
    company_id=OTHER,
)

# Ambiguous checked row without a pick must not write.
blocked = client.post(
    "/api/bills/commit",
    json={
        "supplier_name": "Metro Cash",
        "bill_number": "INV-1042",
        "lines": [
            {
                "checked": True,
                "status": "ambiguous",
                "raw_name": "Cannula",
                "qty": 5,
                "buy_rate": 12,
            }
        ],
    },
    headers=H,
)
check("ambiguous commit refused", blocked.status_code == 400, blocked.status_code)
check("apples still 15 after refused commit", stock_of("89010001") == 15, stock_of("89010001"))

ok = client.post(
    "/api/bills/commit",
    json={
        "supplier_name": "Metro Cash",
        "bill_number": "INV-1042",
        "lines": [
            {
                "checked": True,
                "status": "matched",
                "product_id": "p_apples",
                "barcode": "89010001",
                "name": "Fresh Apples (kg)",
                "qty": 10,
                "buy_rate": 1.4,
            },
            {
                "checked": True,
                "status": "unmatched",
                "create_new": True,
                "name": "Unknown Masala 200g",
                "qty": 3,
                "unit": "pcs",
                "buy_rate": 40,
            },
            {
                "checked": False,
                "status": "matched",
                "product_id": "p_apples",
                "qty": 99,
                "buy_rate": 1.4,
            },
        ],
    },
    headers=H,
)
check("commit is 200", ok.status_code == 200, ok.text[:240])
committed = ok.json() if ok.status_code == 200 else {}
check("two items added", committed.get("added") == 2, committed.get("added"))
check("apples 15 -> 25", stock_of("89010001") == 25, stock_of("89010001"))
apples = fact_store.get(CO, force=True).by_barcode("89010001")
check("costPrice updated from buy rate", apples is not None and abs(apples.cost_price - 1.4) < 0.001,
      None if apples is None else apples.cost_price)
created = fact_store.get(CO, force=True).by_barcode("Unknown Masala 200g")
# offline create uses name as barcode when none is supplied
if created is None:
    created = next(
        (p for p in fact_store.get(CO, force=True).products if p.name == "Unknown Masala 200g"),
        None,
    )
check("new SKU created with opening stock", created is not None and created.quantity == 3,
      None if created is None else created.quantity)
check("rival tenant stock unchanged", stock_of("RIVAL-1", OTHER) == 7, stock_of("RIVAL-1", OTHER))

print("\n== Scan of tenant A never returns tenant B products ==")
bill_ocr.set_extractor(
    lambda *_: {
        "readable": True,
        "supplier_name": "X",
        "bill_number": "1",
        "bill_date": "2026-12-20",
        "total_amount": 10,
        "line_items": [
            {"raw_name": "Rival Espresso Beans", "qty": 1, "unit": "pcs", "buy_rate": 9, "confidence": 0.9}
        ],
    }
)
iso = client.post(
    "/api/bills/scan",
    json={"file_base64": B64, "mime_type": "image/jpeg"},
    headers=H,
)
iso_body = iso.json() if iso.status_code == 200 else {}
iso_line = (iso_body.get("lines") or [{}])[0]
check("rival SKU is not matched in this shop", iso_line.get("status") == "unmatched", iso_line.get("status"))
check("scan still wrote nothing for tenant A", stock_of("89010001") == 25, stock_of("89010001"))

bill_ocr.set_extractor(None)

print("\n" + "=" * 64)
if _failures:
    print(f"{len(_failures)} failure(s)")
    for f in _failures:
        print("  -", f)
    sys.exit(1)
print("All bill scan checks passed.")
