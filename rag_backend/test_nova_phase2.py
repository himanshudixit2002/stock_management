"""Phase 2: session memory, pronouns, expiry, preview edits, nudge anti-spam."""

import asyncio
import sys
import time
from datetime import datetime, timedelta, timezone

sys.path.insert(0, ".")

import testkit  # sets OFFLINE_MODE

import deterministic
import llm as llm_factory
import suggestions
from facts import fact_store
from graph import rag_pipeline
from memory import resolve_pronoun, session_memory
from pending import pending_actions, preview_edit_quantity

CID = testkit.TEST_COMPANY
SID = "phase2-session"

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


def ask(question, session_id=SID, action_id=None):
    pending_actions.get(CID, session_id)  # keep import live for expiry path
    inputs = {
        "question": question,
        "retries": 0,
        "history": [],
        "company_id": CID,
        "business_type": "retail_store",
        "session_id": session_id,
        "permissions": {"*"},
        "facts": fact_store.get(CID, force=True),
    }
    if action_id:
        inputs["confirm_action_id"] = action_id
    return asyncio.run(rag_pipeline.ainvoke(inputs))


print("\n== Preview-edit parser ==")
check("make it 20", preview_edit_quantity("make it 20"), 20)
check("plain add is not an edit", preview_edit_quantity("add 50 units of Fresh Apples"), None)

print("\n== Pronoun write preview ==")
testkit.seed()
session_memory.clear(CID, SID)
pending_actions.clear(CID, SID)

first = ask("how many Fresh Apples do i have")
contains("lookup names the product", first.get("generation"), "Fresh Apples")
check("lookup spent no model call", first.get("llm_calls", 0), 0)

follow = ask("order 20 more of that")
check("follow-up is a preview", follow.get("response_kind"), "preview")
check("follow-up spent no model call", follow.get("llm_calls", 0), 0)
check("nothing written yet", follow.get("executed_actions") or [], [])
pending = follow.get("pending_action") or {}
check("preview tool", pending.get("tool"), "create_purchase_order")
check("preview qty", (pending.get("args") or {}).get("reorder_qty"), 20)
check("preview names apples", pending.get("product_name"), "Fresh Apples (kg)")
check("preview has action_id", bool(pending.get("action_id")), True)
check("preview has expires_at", bool(pending.get("expires_at")), True)
preview = pending.get("preview") or {}
check("preview unit", preview.get("unit") in {"units", "kg", "pcs"}, True)
contains("preview text names apples", follow.get("generation"), "Fresh Apples")

print("\n== Hinglish pronoun price ==")
session_memory.clear(CID, "hinglish")
pending_actions.clear(CID, "hinglish")
ask("Fresh Apples ka stock batao", session_id="hinglish")
price = ask("aur uska price?", session_id="hinglish")
contains("price is grounded", price.get("generation"), "2.50")
contains("price names apples", price.get("generation"), "Fresh Apples")
check("price spent no model call", price.get("llm_calls", 0), 0)

margin = ask("aur uska margin?", session_id="hinglish")
contains("margin is grounded", margin.get("generation"), "1.30")

print("\n== Ambiguous pronoun asks ==")
session_memory.clear(CID, "ambig")
listed = ask("show me low stock items", session_id="ambig")
check("list returned rows", len(listed.get("items") or []) > 1, True)
asked = ask("order 20 more of that", session_id="ambig")
check("ambiguous follow-up does not preview", asked.get("pending_action"), None)
contains("asks which product", asked.get("generation"), "which product")

print("\n== Edited preview needs re-confirmation ==")
session_memory.clear(CID, "edit")
pending_actions.clear(CID, "edit")
previewed = ask("add 50 units of Fresh Apples", session_id="edit")
old_id = (previewed.get("pending_action") or {}).get("action_id")
edited = ask("make it 20", session_id="edit")
check("edit stays a preview", edited.get("response_kind"), "preview")
check("edit did not write", edited.get("executed_actions") or [], [])
new_pending = edited.get("pending_action") or {}
check("edited qty", (new_pending.get("args") or {}).get("qty_change"), 20)
check("edit minted a new action_id", new_pending.get("action_id") != old_id, True)
check(
    "stock still original before confirm",
    fact_store.get(CID, force=True).by_barcode("89010001").quantity,
    15,
)

stale = ask("yes", session_id="edit", action_id=old_id)
check("stale action_id did not write", stale.get("executed_actions") or [], [])
check(
    "stock unchanged after stale confirm",
    fact_store.get(CID, force=True).by_barcode("89010001").quantity,
    15,
)
check("newer preview still pending", pending_actions.get(CID, "edit") is not None, True)

confirmed = ask("yes", session_id="edit", action_id=new_pending.get("action_id"))
check("fresh confirm wrote", bool(confirmed.get("executed_actions")), True)
check(
    "stock moved by the edited quantity",
    fact_store.get(CID, force=True).by_barcode("89010001").quantity,
    35,
)

print("\n== Cancel that is still a cancel ==")
testkit.seed()
session_memory.clear(CID, "cancel")
ask("how many Fresh Apples do i have", session_id="cancel")
ask("add 10 units of Fresh Apples", session_id="cancel")
cancelled = ask("no, cancel that", session_id="cancel")
contains("cancel wording", cancelled.get("generation"), "cancel")
check("cancel left no pending", pending_actions.get(CID, "cancel"), None)
check(
    "cancel did not move stock",
    fact_store.get(CID, force=True).by_barcode("89010001").quantity,
    15,
)

print("\n== Batch expiry ==")
soon = (datetime.now(timezone.utc) + timedelta(days=10)).date().isoformat()
later = (datetime.now(timezone.utc) + timedelta(days=90)).date().isoformat()
facts = testkit.seed(
    batches=[
        {
            "id": "b1",
            "productId": "p_apples",
            "productName": "Fresh Apples (kg)",
            "batchNumber": "APL-1",
            "expiryDate": soon,
            "quantity": 6,
            "status": "active",
        },
        {
            "id": "b2",
            "productId": "p_milk",
            "productName": "Organic Whole Milk 1L",
            "batchNumber": "MLK-9",
            "expiryDate": later,
            "quantity": 8,
            "status": "active",
        },
    ]
)
check("loaded both batches", len(facts.batches), 2)
check("one batch expires within 30 days", len(facts.expiring_soon()), 1)
expiry = deterministic.answer("which products are expiring soon?", facts, CID)
contains("expiry names the soon batch", expiry.text, "Fresh Apples")
contains("expiry names the batch number", expiry.text, "APL-1")
excludes("later batch is not listed as soon", expiry.text, "MLK-9")

empty = testkit.seed()
honest = deterministic.answer("what's expiring soon?", empty, CID)
contains("honest when no batches", honest.text, "no batch records")

print("\n== Margin anomalies ==")
odd = testkit.seed(
    [
        {
            "id": "z",
            "barcode": "ZEROCOST",
            "name": "Mystery Widget",
            "stock": 4,
            "min_threshold": 2,
            "cost_price": 0,
            "selling_price": 9,
        }
    ]
)
flagged = deterministic.answer("what's the margin on Mystery Widget?", odd, CID)
contains("zero cost is honest", flagged.text, "cost price of")
excludes("does not invent a past margin", flagged.text, "used to")

print("\n== Nudge anti-spam ==")
facts = testkit.seed()
session_memory.clear(CID, "nudge")
mem = session_memory.get(CID, "nudge")
kind1, text1 = suggestions.pick_nudge(
    facts, "what is my total inventory value", memory=mem
)
check("first read turn can nudge", bool(kind1 and text1), True)
mem.nudges_shown = [kind1]
kind2, text2 = suggestions.pick_nudge(
    facts, "what is my total inventory value", memory=mem
)
check("same kind is not repeated", kind2 == kind1, False)

blocked_kind, blocked_text = suggestions.pick_nudge(
    facts,
    "add 50 units of Fresh Apples",
    kind="preview",
    memory=mem,
    state={"response_kind": "preview", "pending_action": {"tool": "update_stock"}},
)
check("no nudge on a write preview", blocked_kind, None)

print("\n== LLM timeout is configurable and defaults safely ==")
import os
check("default timeout is generous (>= 10s)", llm_factory.LLM_TIMEOUT_SECONDS >= 10.0, True)
_prev_timeout_env = os.environ.get("LLM_TIMEOUT_SECONDS")
_prev_timeout_val = llm_factory.LLM_TIMEOUT_SECONDS
try:
    os.environ["LLM_TIMEOUT_SECONDS"] = "1.5"
    llm_factory.LLM_TIMEOUT_SECONDS = float(os.environ["LLM_TIMEOUT_SECONDS"])
    check("timeout override under two seconds", llm_factory.LLM_TIMEOUT_SECONDS < 2.0, True)
    started = time.perf_counter()
    # No provider in CI: get_llm returns quickly rather than hanging.
    llm_factory.get_llm(llm_factory.ROUTER)
    elapsed = time.perf_counter() - started
    check("provider lookup finishes quickly", elapsed < 2.0, True)
finally:
    llm_factory.LLM_TIMEOUT_SECONDS = _prev_timeout_val
    if _prev_timeout_env is None:
        os.environ.pop("LLM_TIMEOUT_SECONDS", None)
    else:
        os.environ["LLM_TIMEOUT_SECONDS"] = _prev_timeout_env

print("\n== Memory resolve helper ==")
session_memory.clear(CID, "helper")
ask("how many Fresh Apples do i have", session_id="helper")
mem = session_memory.get(CID, "helper")
resolved = resolve_pronoun("order 20 more of that", mem, fact_store.get(CID))
check("pronoun resolves", resolved.get("status"), "resolved")
check(
    "resolved to apples",
    getattr(resolved.get("product"), "barcode", None),
    "89010001",
)

print("\n" + "=" * 60)
if _failures:
    print(f"{len(_failures)} FAILURE(S):")
    for f in _failures:
        print(" -", f)
    sys.exit(1)
print("All Nova phase 2 tests passed.")
