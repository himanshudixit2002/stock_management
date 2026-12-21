"""Regression tests for security, correctness, and hardening audit fixes."""

from __future__ import annotations

import asyncio
import base64
from datetime import datetime, timedelta, timezone
from fastapi import HTTPException
from fastapi.testclient import TestClient

import testkit  # sets OFFLINE_MODE

import agent_swarm
import auth
import bill_ocr
import bills
import cache
import deterministic
import facts as facts_mod
import main
import memory
import nodes
import pending
import plan_limits
import writes
from graph import rag_pipeline


def test_c1_sid_prevents_spoofing_other_users_slot():
    alice = auth.Principal(uid="alice", company_id="c1")
    bob = auth.Principal(uid="bob", company_id="c1")
    alice_default = main._sid(main.QueryRequest(question="hi"), alice)
    bob_spoof = main._sid(main.QueryRequest(question="hi", session_id="uid:alice"), bob)
    bob_same_sid = main._sid(main.QueryRequest(question="hi", session_id=alice_default), bob)
    assert alice_default != bob_spoof
    assert alice_default != bob_same_sid


def test_c1_viewer_cannot_park_write_preview():
    facts = testkit.seed()
    pending.pending_actions.clear(testkit.TEST_COMPANY, "viewer-no-preview")
    state = asyncio.run(
        rag_pipeline.ainvoke(
            {
                "question": "add 10 units of Fresh Apples",
                "company_id": testkit.TEST_COMPANY,
                "session_id": "viewer-no-preview",
                "permissions": {"canViewProducts"},
                "facts": facts,
            }
        )
    )
    assert state.get("pending_action") is None
    assert pending.pending_actions.get(testkit.TEST_COMPANY, "viewer-no-preview") is None
    assert "permission" in (state.get("generation") or "").lower()


def test_c1_pop_if_match_preserves_newer_preview_and_drops_expired():
    store = pending.PendingActionStore(ttl_seconds=60)
    a1 = store.put("c1", "s1", {"tool": "update_stock", "args": {"qty_change": 5}})
    status, live = store.pop_if_match("c1", "s1", expected_action_id="stale-id")
    assert status == "mismatch"
    assert live["action_id"] == a1["action_id"]
    assert store.get("c1", "s1")["action_id"] == a1["action_id"]

    expired_at = (datetime.now(timezone.utc) - timedelta(seconds=5)).isoformat()
    store.put("c1", "s2", {"tool": "update_stock", "expires_at": expired_at})
    exp_status, exp_action = store.pop_if_match("c1", "s2")
    assert exp_status == "missing"
    assert exp_action is None
    assert store.get("c1", "s2") is None


def test_c3_invoice_and_margin_rbac_gating():
    due_past = (datetime.now(timezone.utc) - timedelta(days=5)).date().isoformat()
    facts = testkit.seed(
        invoices=[
            {
                "id": "inv1",
                "invoiceNumber": "INV-SECRET",
                "invoiceType": "sales",
                "status": "overdue",
                "customerName": "Secret Party",
                "grandTotal": 9999,
                "amountPaid": 0,
                "dueDate": due_past,
                "items": [{"quantity": 1, "unitPrice": 100, "unitCostAtSale": 40}],
            }
        ]
    )
    denied = deterministic.answer(
        "Which customers have overdue payments today?",
        facts,
        testkit.TEST_COMPANY,
        can_view_invoices=False,
    )
    assert denied is not None
    assert "Secret Party" not in denied.text
    assert "9,999" not in denied.text
    assert "INV-SECRET" not in denied.text
    assert "canViewInvoices" in denied.text

    val_denied = deterministic.answer(
        "what is my total inventory value",
        facts,
        testkit.TEST_COMPANY,
        can_view_invoices=False,
    )
    assert "Realized sales margin" not in val_denied.text

    summary_no_inv = facts.summary(include_invoices=False)
    for key in ("invoice_count", "total_overdue", "realized_margin", "realized_revenue"):
        assert key not in summary_no_inv
    assert "Realized margin" not in facts.summary_line(include_invoices=False)
    tool_sum = nodes.run_read_tool("inventory_summary", {}, facts, include_invoices=False)
    assert "realized_margin" not in tool_sum
    assert "total_overdue" not in tool_sum


def test_c5_hinglish_confirm_and_cancel_hardening():
    bad_confirms = [
        "karo mat",
        "bhai cancel karo",
        "order cancel karo",
        "haan lekin 20",
        "theek hai baad mein",
        "haan par price kya hai",
        "delete karo",
        "band karo",
    ]
    for phrase in bad_confirms:
        assert not pending.is_confirmation(phrase), f"should not confirm: {phrase!r}"

    for phrase in ("bhai cancel karo", "order cancel karo", "band karo", "karo mat", "no, cancel that"):
        assert pending.is_cancellation(phrase), f"should cancel: {phrase!r}"
    assert not pending.is_cancellation("invoice no")

    for phrase in ("confirm", "yes", "yes please", "haan", "haan kar do", "theek hai", "ok confirm"):
        assert pending.is_confirmation(phrase), f"should confirm: {phrase!r}"


def test_c6_bill_commit_idempotency_and_limits(tmp_path):
    testkit.seed(
        [
            {
                "id": "p_a",
                "barcode": "89010001",
                "name": "Fresh Apples (kg)",
                "stock": 10,
                "min_threshold": 5,
                "category": "Produce",
                "cost_price": 2.0,
                "selling_price": 5.0,
            }
        ]
    )
    payload = {
        "supplier_name": "Metro",
        "bill_number": "B-1",
        "idempotency_key": "bill_idem_key_001",
        "lines": [
            {"checked": True, "status": "matched", "product_id": "p_a", "qty": 5, "buy_rate": 3.0},
            {"checked": True, "status": "matched", "product_id": "p_a", "qty": 4, "buy_rate": 3.5},
        ],
    }
    first = bills.commit_bill(testkit.TEST_COMPANY, payload, can_edit_products=False)
    assert first["success"] is True
    assert first["added"] == 2
    assert first["results"][1]["old_stock"] == 15
    assert first["results"][1]["new_stock"] == 19
    # Without canEditProducts, live costPrice is preserved.
    apple = facts_mod.fact_store.get(testkit.TEST_COMPANY, force=True).by_id("p_a")
    assert apple.quantity == 19
    assert apple.cost_price == 2.0

    replay = bills.commit_bill(testkit.TEST_COMPANY, payload, can_edit_products=False)
    assert replay == first
    assert facts_mod.fact_store.get(testkit.TEST_COMPANY, force=True).by_id("p_a").quantity == 19

    # Reject bad key, fractional qty, negative/non-finite rate, too many lines.
    assert bills.commit_bill(testkit.TEST_COMPANY, {**payload, "idempotency_key": "bad!"}).get("error") == "invalid_idempotency_key"
    assert bills.commit_bill(
        testkit.TEST_COMPANY,
        {"lines": [{"product_id": "p_a", "qty": 1.5, "buy_rate": 1.0}]},
    ).get("error") == "invalid_qty"
    assert bills.commit_bill(
        testkit.TEST_COMPANY,
        {"lines": [{"product_id": "p_a", "qty": 1, "buy_rate": float("nan")}]},
    ).get("error") == "invalid_rate"
    assert bills.commit_bill(
        testkit.TEST_COMPANY,
        {"lines": [{"product_id": "p_a", "qty": 1, "buy_rate": -5.0}]},
    ).get("error") == "invalid_rate"
    assert bills.commit_bill(
        testkit.TEST_COMPANY,
        {"lines": [{"product_id": "p_a", "qty": 1, "buy_rate": 1.0}] * (bills.MAX_BILL_LINES + 1)},
    ).get("error") == "too_many_lines"


def test_h1_super_admin_gate_and_metrics_token(monkeypatch):
    monkeypatch.setattr(auth, "_OFFLINE", False)
    monkeypatch.setattr(auth, "_verify", lambda tok: "u_admin" if tok == "adm" else "u_super")
    monkeypatch.setattr(auth, "_is_super_admin", lambda uid: uid == "u_super")
    monkeypatch.setenv("METRICS_TOKEN", "secret-scrape-token")
    client = TestClient(main.app, raise_server_exceptions=False)

    assert client.get("/api/cache/stats", headers={"Authorization": "Bearer adm", "x-company-id": "c1"}).status_code == 403
    assert client.get("/api/observability/summary", headers={"Authorization": "Bearer adm"}).status_code == 403
    assert client.get("/api/cache/stats", headers={"Authorization": "Bearer sup"}).status_code == 200
    assert client.get("/api/cache/stats", headers={"Authorization": "Bearer secret-scrape-token"}).status_code == 200


def test_h3_inactive_company_blocked(monkeypatch):
    monkeypatch.setattr(auth, "_OFFLINE", False)
    auth._company_status_cache.clear()
    monkeypatch.setattr(auth, "_doc", lambda *p: {"status": "suspended"} if p == ("companies", "c_dead") else None)
    try:
        auth.ensure_company_active("c_dead")
        raise AssertionError("expected 403 for suspended workspace")
    except HTTPException as exc:
        assert exc.status_code == 403
        assert exc.detail["error"] == "company_inactive"


def test_h4_cache_clear_scoped_in_memory(tmp_path):
    c = cache.AnswerCache(db_path=str(tmp_path / "c.db"))
    payload = {"answer": "ok", "intent": "ANALYTICS"}
    c.set("q", "co_a", "fp1", payload, scope="s1")
    c.set("q", "co_b", "fp1", payload, scope="s1")
    c.set("q", "co_a", "fp1", {"answer": "other", "intent": "ANALYTICS"}, scope="s2")
    assert c.get("q", "co_a", "fp1", scope="s2")["answer"] == "other"
    assert c.get("q", "co_a", "fp1", scope="s1")["answer"] == "ok"
    c.clear("co_a")
    assert len(c._memory) == 1
    assert c.get("q", "co_b", "fp1", scope="s1") == payload


def test_h5_bill_upload_rejects_non_file_multipart():
    client = TestClient(main.app, raise_server_exceptions=False)
    res = client.post(
        "/api/bills/scan",
        data={"file": "not-an-upload-file"},
        headers=testkit.headers(),
    )
    assert res.status_code == 400


def test_h6_h9_bill_ocr_hardening():
    assert bill_ocr._as_confidence("nan") == 0.0
    assert bill_ocr._as_confidence("inf") == 0.0
    assert bill_ocr._as_confidence(True) == 0.0

    fake_jpeg = b"\xff\xd8\xff" + b"\x00" * 16
    assert bill_ocr.sniff_mime(fake_jpeg, "image/jpeg") == "image/jpeg"
    try:
        bill_ocr.sniff_mime(fake_jpeg, "application/pdf")
        raise AssertionError("expected mime_mismatch")
    except bill_ocr.BillOcrError as exc:
        assert exc.code == "mime_mismatch"

    try:
        bill_ocr.decode_base64_payload(base64.b64encode(b"abc").decode() + "!!!")
        raise AssertionError("expected invalid_base64")
    except bill_ocr.BillOcrError as exc:
        assert exc.code == "invalid_base64"

    parsed = bill_ocr._parse_model_json('prefix {"readable": true, "line_items": []} trailing {bad}')
    assert parsed["readable"] is True

    assert bill_ocr._classify_provider_error(TimeoutError("deadline")).status_code == 504
    assert bill_ocr._classify_provider_error(RuntimeError("429 RESOURCE_EXHAUSTED")).status_code == 429
    assert bill_ocr._classify_provider_error(RuntimeError("401 invalid api_key")).status_code == 503


def test_h8_plan_limits_fail_closed_and_dotted_patch():
    class _BrokenCol:
        def count(self):
            raise RuntimeError("boom")

        def stream(self):
            raise RuntimeError("boom")

    class _BrokenDoc:
        def collection(self, _):
            return _BrokenCol()

    class _BrokenClient:
        def collection(self, _):
            return self

        def document(self, _):
            return _BrokenDoc()

    try:
        plan_limits.collection_count(_BrokenClient(), "c1", plan_limits.PRODUCTS)
        raise AssertionError("expected PlanLimitUnavailableError")
    except plan_limits.PlanLimitUnavailableError:
        pass

    assert plan_limits.usage_write({"counts": {"invoices": 9}}, plan_limits.PRODUCTS, 3) == {
        "counts.products": 3
    }


def test_h10_pronoun_avoids_relative_and_dummy_it():
    assert not memory.has_pronoun("items that are low stock")
    assert not memory.has_pronoun("Milk that just arrived")
    assert not memory.has_pronoun("is it possible to export?")
    assert memory.has_pronoun("order 20 more of that")
    assert memory.has_pronoun("make it 20")
    assert memory.has_pronoun("aur uska price?")


def test_h11_swarm_approve_is_atomic():
    testkit.seed()
    swarm = agent_swarm.AutonomousSwarm()
    pending_map = swarm.pending_pos_for(testkit.TEST_COMPANY)
    pending_map["PO-1"] = {
        "po_id": "PO-1",
        "company_id": testkit.TEST_COMPANY,
        "barcode": "89010001",
        "quantity": 5,
    }
    first = swarm.approve_pending_po("PO-1", testkit.TEST_COMPANY)
    second = swarm.approve_pending_po("PO-1", testkit.TEST_COMPANY)
    assert first["status"] == "APPROVED"
    assert second["code"] == "not_found"


def test_h12_transaction_omits_missing_cost_at_sale():
    p = facts_mod.ProductFact(id="p1", barcode="1", name="Item", cost_price=0.0)
    missing = writes._transaction_payload(
        p, "stock_out", 2, "sale", datetime.now(timezone.utc),
        cost_price=None, cost_price_provided=True,
    )
    assert "unitCostAtSale" not in missing

    zero = writes._transaction_payload(
        p, "stock_out", 2, "sale", datetime.now(timezone.utc),
        cost_price=0.0, cost_price_provided=True,
    )
    assert zero["unitCostAtSale"] == 0.0


def test_h13_ist_date_boundaries():
    # 2026-12-21T20:00:00Z is 2026-12-22 01:30 IST.
    now_utc = datetime(2026, 12, 21, 20, 0, 0, tzinfo=timezone.utc)
    due_dec21 = datetime(2026, 12, 21, 18, 0, 0, tzinfo=timezone.utc)  # 23:30 IST Dec 21
    inv = facts_mod.InvoiceFact(
        id="i1", invoice_number="1", invoice_type="sales", status="sent",
        customer_id="c1", customer_name="C", grand_total=100, outstanding=100,
        due_date=due_dec21,
    )
    assert inv.days_overdue(now=now_utc) == 1

    exp_dec22 = datetime(2026, 12, 22, 0, 0, 0, tzinfo=timezone.utc)  # 05:30 IST Dec 22
    batch = facts_mod.BatchFact(
        id="b1", product_id="p1", product_name="Milk", batch_number="B1",
        expiry_date=exp_dec22, quantity=5,
    )
    assert batch.days_until_expiry(now=now_utc) == 0


def test_h22_and_medium_fixes():
    assert "https://gpbstockinventory.web.app" in main._ALLOWED_ORIGINS
    assert "https://gpbstockinventory.firebaseapp.com" in main._ALLOWED_ORIGINS

    try:
        auth._validate_company_id("bad/company")
        raise AssertionError("expected 400")
    except HTTPException as exc:
        assert exc.status_code == 400

    margin = facts_mod.realized_margin_from_invoices(
        [
            {
                "invoiceType": "sales",
                "status": "refunded",
                "items": [{"quantity": 1, "unitPrice": 100, "unitCostAtSale": 10}],
            },
            {
                "invoiceType": "sales",
                "status": "paid",
                "invoiceDiscount": 20,
                "items": [
                    {"quantity": 1, "unitPrice": 100, "unitCostAtSale": 40},
                    {"quantity": 1, "unitPrice": 100},  # legacy, no cost
                ],
            },
        ]
    )
    # 20 discount split proportionally (10 each) -> known-cost line net revenue = 90, cost = 40.
    assert margin["realized_revenue"] == 90.0
    assert margin["realized_cogs"] == 40.0
    assert margin["realized_margin"] == 50.0
    assert margin["realized_margin_excluded_legacy_lines"] == 1

    assert facts_mod.invoice_outstanding({"status": "refunded", "grandTotal": 500}) == 0.0

    # Expiry grounded items should not mimic low-stock restock cards.
    soon = (datetime.now(timezone.utc) + timedelta(days=5)).date().isoformat()
    exp_facts = testkit.seed(
        batches=[
            {
                "id": "b1",
                "productId": "p_apples",
                "productName": "Fresh Apples (kg)",
                "batchNumber": "APL-1",
                "expiryDate": soon,
                "quantity": 3,
                "status": "active",
            }
        ]
    )
    ans = deterministic.answer("what is expiring soon?", exp_facts, testkit.TEST_COMPANY)
    assert ans.items and ans.items[0]["health"] == "expiring"
    assert ans.items[0]["days_of_cover"] is None
    assert ans.items[0]["threshold"] == 0
    assert ans.items[0]["expiry_days"] is not None
