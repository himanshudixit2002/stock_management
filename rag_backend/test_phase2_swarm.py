import testkit  # noqa: F401  (sets OFFLINE_MODE before anything loads)
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))

from agent_swarm import AutonomousSwarm
from inventory_db import db_instance

def test_swarm_autopilot_sweep():
    print("--- 1. Testing Swarm Autopilot Sweep ---")
    swarm = AutonomousSwarm(db=db_instance)
    
    # Ingest a low stock item needing reorder
    db_instance.upsert_product({
        "barcode": "TEST-SKU-99",
        "name": "Autonomous Test Widget",
        "stock": 2,
        "min_threshold": 15,
        "cost_price": 50.0,
        "selling_price": 100.0,
        "sales_velocity": 5,
        "lead_time_days": 3
    })
    
    # Ingest a dead stock item needing clearance
    db_instance.upsert_product({
        "barcode": "DEAD-SKU-01",
        "name": "Dead Stock Gadget",
        "stock": 40,
        "min_threshold": 5,
        "cost_price": 10.0,
        "selling_price": 30.0,
        "sales_velocity": 0,
        "lead_time_days": 7
    })
    
    # Ingest a low margin supplier item
    db_instance.upsert_product({
        "barcode": "MARGIN-SKU-02",
        "name": "Low Margin Cable",
        "stock": 100,
        "min_threshold": 10,
        "cost_price": 95.0,
        "selling_price": 100.0,
        "sales_velocity": 2,
        "lead_time_days": 2
    })
    
    sweep_results = swarm.run_full_autopilot_sweep(company_id="default")

    assert len(sweep_results["reorders_processed"]) >= 1, "Reorder agent failed to pick up low stock SKU"
    assert len(sweep_results["supplier_alerts"]) >= 1, "Supplier watch agent failed to flag low margin SKU"

    # These fixtures have no transaction history, so nothing has *demonstrably*
    # stopped selling — it simply is not being recorded. Recommending clearance
    # markdowns on that basis would be acting on missing data, so the decay
    # agent must stay silent here.
    assert len(sweep_results["clearance_recommendations"]) == 0, (
        "Decay agent recommended markdowns without any movement history to justify them"
    )

    print(f"✅ Reorders Processed: {len(sweep_results['reorders_processed'])}")
    print(f"✅ Supplier Alerts: {len(sweep_results['supplier_alerts'])}")
    print("✅ Decay agent correctly silent when there is no movement history")

    # ...and it must still fire when the history genuinely shows a non-mover.
    _assert_clearance_fires_with_real_history(swarm)


def _assert_clearance_fires_with_real_history(swarm):
    from datetime import datetime, timedelta, timezone
    from facts import InventoryFacts, derive_product_fact, fact_store

    now = datetime.now(timezone.utc)
    cid = "swarm_history_co"

    def raw(pid, qty, threshold=5):
        return {
            "id": pid, "barcode": pid, "name": f"Product {pid}", "quantity": qty,
            "lowStockThreshold": threshold, "costPrice": 10.0, "sellingPrice": 30.0,
            "locationQuantities": {"Main": qty},
        }

    # Nine movers plus one genuine non-mover: 90% coverage, so the ledger is
    # trustworthy and the non-mover really is dead stock.
    history = {f"mover{i}": [(now - timedelta(days=d), "stock_out", 2) for d in range(1, 91)]
               for i in range(9)}
    products = [derive_product_fact(raw(f"mover{i}", 300), history, {}, 90, now) for i in range(9)]
    products.append(derive_product_fact(raw("stale", 200), history, {}, 90, now))

    facts = InventoryFacts(cid, 0, __import__("time").time(), 90, products).index()
    assert facts.history_is_reliable, "fixture should have trustworthy history"
    fact_store._cache[cid] = facts

    sweep = swarm.run_full_autopilot_sweep(company_id=cid)
    assert len(sweep["clearance_recommendations"]) >= 1, (
        "Decay agent missed genuine dead stock despite trustworthy history"
    )
    print(f"✅ Decay agent fires on real dead stock: {len(sweep['clearance_recommendations'])} recommendation(s)")

def test_po_approval_workflow():
    print("--- 2. Testing 1-Click PO Approval Workflow ---")
    swarm = AutonomousSwarm(db=db_instance)
    
    # Force a high-cost reorder item ($500 x 50 = $25,000) exceeding $1,000 spend cap
    db_instance.upsert_product({
        "barcode": "EXPENSIVE-SKU-100",
        "name": "High Value Industrial Server",
        "stock": 1,
        "min_threshold": 10,
        "cost_price": 500.0,
        "selling_price": 1000.0,
        "sales_velocity": 2,
        "lead_time_days": 5
    })
    
    sweep_res = swarm.run_full_autopilot_sweep(company_id="default")
    pending = swarm.pending_pos_for("default")
    assert len(pending) >= 1, "High cost PO was not queued for approval"

    po_id = list(pending.keys())[0]
    print(f"✅ PO Queued for Approval: {po_id} (Details: {pending[po_id]})")

    # Another company must not see or approve default's queued PO.
    assert po_id not in swarm.pending_pos_for("other_co")
    denied = swarm.approve_pending_po(po_id, company_id="other_co")
    assert denied["status"] == "ERROR", "Cross-tenant PO approval should be rejected"
    assert denied.get("code") == "not_found"
    assert po_id in swarm.pending_pos_for("default"), "Cross-tenant approve mutated the owner's queue"

    # Test approval
    approval_res = swarm.approve_pending_po(po_id, company_id="default")
    assert approval_res["status"] == "APPROVED", "PO approval failed"
    assert po_id not in swarm.pending_pos_for("default"), "PO remained in pending queue after approval"
    print(f"✅ PO Approved successfully: {approval_res['message']}")


def test_upsert_and_ledger_tenant_isolation():
    db_instance.upsert_product(
        {"barcode": "ISO-1", "name": "Tenant A Item", "stock": 5},
        company_id="tenant_iso_a",
    )
    assert db_instance.get_product("ISO-1", company_id="tenant_iso_a") is not None
    assert db_instance.get_product("ISO-1", company_id="tenant_iso_b") is None
    db_instance.add_action_log("TEST_LOG", {"ok": True}, company_id="tenant_iso_a")
    assert len(db_instance._get_company("tenant_iso_a")["action_ledger"]) >= 1
    assert all(
        e.get("action") != "TEST_LOG"
        for e in db_instance._get_company("tenant_iso_b")["action_ledger"]
    )
    print("✅ upsert_product and add_action_log are tenant-scoped.")

def test_swarm_rest_endpoints():
    print("--- 3. Testing Swarm REST API Endpoints ---")
    from fastapi.testclient import TestClient
    from main import app
    
    client = TestClient(app)
    H = testkit.headers()
    
    # 1. Trigger Autopilot POST
    resp_ap = client.post("/api/swarm/autopilot", headers=H)
    assert resp_ap.status_code == 200
    ap_body = resp_ap.json()
    assert ap_body["status"] == "success"
    print(f"✅ POST /api/swarm/autopilot returned: {ap_body['status']}")
    
    # 2. Get Swarm Logs GET
    resp_logs = client.get("/api/swarm/logs", headers=H)
    assert resp_logs.status_code == 200
    log_body = resp_logs.json()
    assert "episodic_memory" in log_body
    print(f"✅ GET /api/swarm/logs returned {len(log_body['episodic_memory'])} entries")

if __name__ == "__main__":
    test_swarm_autopilot_sweep()
    test_po_approval_workflow()
    test_upsert_and_ledger_tenant_isolation()
    test_swarm_rest_endpoints()
    print("\n🎉 ALL PHASE 2 SWARM TESTS PASSED SUCCESSFULLY!")
