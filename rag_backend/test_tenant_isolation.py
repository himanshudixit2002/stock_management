"""Answers must come from the caller's own workspace — nothing else.

Every assistant answer is built from an `InventoryFacts` snapshot, and every
snapshot is keyed by company. This proves the property end to end rather than
by inspection: two workspaces with deliberately different catalogs ask the same
questions in the same process, and neither ever sees the other's products.

The paths that could break it are all covered: the fact store, the answer cache
(a shared key would serve one tenant's numbers to another), the pending-action
store (a confirm landing on someone else's preview), and the bulk selectors,
which resolve a whole product set rather than one named item.
"""

import sys

sys.path.insert(0, ".")

import testkit  # sets OFFLINE_MODE

from fastapi.testclient import TestClient

import auth
import bulk
import deterministic
import main
from facts import fact_store
from memory import session_memory
from pending import pending_actions

ACME = "acme_co"
RIVAL = "rival_co"

ACME_PRODUCTS = [
    {"id": "a1", "barcode": "ACME-1", "name": "Acme Cannula 18G", "stock": 4,
     "min_threshold": 40, "category": "Medical", "cost_price": 2.0, "selling_price": 5.0},
    {"id": "a2", "barcode": "ACME-2", "name": "Acme Gauze Roll", "stock": 900,
     "min_threshold": 50, "category": "Medical", "cost_price": 1.0, "selling_price": 3.0},
]
RIVAL_PRODUCTS = [
    {"id": "r1", "barcode": "RIVAL-1", "name": "Rival Espresso Beans", "stock": 2,
     "min_threshold": 30, "category": "Beverages", "cost_price": 9.0, "selling_price": 20.0},
]

_failures = []


def check(label, actual, expected):
    ok = actual == expected
    if not ok:
        _failures.append(f"{label}: expected {expected!r}, got {actual!r}")
    print(f"  {'PASS' if ok else 'FAIL'}  {label}: {actual!r}")


def excludes(label, haystack, needle):
    ok = needle.lower() not in (haystack or "").lower()
    if not ok:
        _failures.append(f"{label}: {needle!r} leaked into the answer")
    print(f"  {'PASS' if ok else 'FAIL'}  {label}")


def contains(label, haystack, needle):
    ok = needle.lower() in (haystack or "").lower()
    if not ok:
        _failures.append(f"{label}: {needle!r} missing")
    print(f"  {'PASS' if ok else 'FAIL'}  {label}")


client = TestClient(main.app)


def as_user(uid, company_id):
    """Install a verified principal, the way the auth dependency would."""
    principal = auth.Principal(uid=uid, company_id=company_id)
    main.app.dependency_overrides[auth.verified_principal_rate_limited] = lambda: principal
    return principal


def ask(question, uid, company_id, session_id=None):
    as_user(uid, company_id)
    body = {"question": question, "company_id": company_id}
    if session_id:
        body["session_id"] = session_id
    response = client.post("/api/chat", json=body)
    assert response.status_code == 200, (response.status_code, response.text[:300])
    return response.json()


testkit.seed(ACME_PRODUCTS, company_id=ACME)
testkit.seed(RIVAL_PRODUCTS, company_id=RIVAL)
main.answer_cache.clear(ACME)
main.answer_cache.clear(RIVAL)


print("\n== Each workspace sees only its own catalog ==")
acme = ask("what is low stock", "u_acme", ACME)
rival = ask("what is low stock", "u_rival", RIVAL)

contains("acme sees its own product", acme["answer"], "Acme Cannula")
excludes("acme never sees the other tenant", acme["answer"], "Rival")
excludes("nor its barcodes", acme["answer"], "RIVAL-1")
contains("rival sees its own product", rival["answer"], "Rival Espresso")
excludes("rival never sees the other tenant", rival["answer"], "Acme")
check(
    "and the item rows are scoped too",
    [i["barcode"] for i in rival["items"]],
    ["RIVAL-1"],
)


print("\n== The answer cache is keyed per workspace ==")
# Same question, same wording, same process. A shared key would hand the second
# caller the first caller's numbers.
again_acme = ask("what is low stock", "u_acme", ACME)
again_rival = ask("what is low stock", "u_rival", RIVAL)
contains("acme still gets acme", again_acme["answer"], "Acme Cannula")
excludes("even from cache", again_acme["answer"], "Rival")
contains("rival still gets rival", again_rival["answer"], "Rival Espresso")
excludes("even from cache", again_rival["answer"], "Acme")


print("\n== A bulk selector resolves against the caller's own products ==")
acme_bulk = ask("add 10 units to all low stock items", "u_acme", ACME, "s_acme")
rival_bulk = ask("add 10 units to all low stock items", "u_rival", RIVAL, "s_rival")

check(
    "acme's targets are acme's",
    sorted(t["barcode"] for t in acme_bulk["pending_action"]["targets"]),
    ["ACME-1"],
)
check(
    "rival's targets are rival's",
    sorted(t["barcode"] for t in rival_bulk["pending_action"]["targets"]),
    ["RIVAL-1"],
)
excludes("no cross-tenant product in the preview", acme_bulk["answer"], "Espresso")


print("\n== A confirm cannot reach another workspace's pending action ==")
# Both previews are live at once. Confirming in one must not touch the other.
confirmed = ask("confirm", "u_acme", ACME, "s_acme")
check("acme's own change applied", confirmed["executed_actions"][0]["result"]["applied"], 1)

acme_after = fact_store.get(ACME, force=True)
rival_after = fact_store.get(RIVAL, force=True)
check("acme's stock moved", acme_after.by_barcode("ACME-1").quantity, 14)
check("rival's stock did not", rival_after.by_barcode("RIVAL-1").quantity, 2)
rival_sid = main._sid(main.QueryRequest(question="", session_id="s_rival"), auth.Principal(uid="u_rival", company_id=RIVAL))
acme_sid = main._sid(main.QueryRequest(question="", session_id="s_acme"), auth.Principal(uid="u_acme", company_id=ACME))
check("rival's preview is still pending", pending_actions.get(RIVAL, rival_sid) is not None, True)
check("raw session_id is not directly addressable", pending_actions.get(RIVAL, "s_rival"), None)

# ...and a same-named session in the other workspace is a different slot.
check("acme's slot is now empty", pending_actions.get(ACME, acme_sid), None)
pending_actions.clear(RIVAL, rival_sid)


print("\n== Two people in one workspace don't share a pending action ==")
# The session id used to default to the *company* id, so two members who sent
# none shared a slot: one could confirm a change the other had previewed, and
# it would run under the confirmer's permissions.
testkit.seed(ACME_PRODUCTS, company_id=ACME)
main.answer_cache.clear(ACME)

first = ask("deduct 3 units from all products", "u_one", ACME)
check("the preview is armed", first["pending_action"]["tool"], "__bulk__")

# A second member, no session id, says "confirm" out of the blue.
second = ask("confirm", "u_two", ACME)
check("it did not execute for them", second.get("executed_actions"), [])
after = fact_store.get(ACME, force=True)
check("nothing was deducted", after.by_barcode("ACME-2").quantity, 900)

# The person who asked for it can still confirm their own.
mine = ask("confirm", "u_one", ACME)
check("the original caller still can", mine["executed_actions"][0]["result"]["applied"], 2)
pending_actions.clear(ACME, main._sid(main.QueryRequest(question=""), auth.Principal(uid="u_one", company_id=ACME)))


print("\n== Session memory is keyed by workspace, not by session name alone ==")
# The same session id in two companies must not share focus. Otherwise
# "order 20 more of that" in one workspace could preview the other tenant's SKU.
testkit.seed(ACME_PRODUCTS, company_id=ACME)
testkit.seed(RIVAL_PRODUCTS, company_id=RIVAL)
main.answer_cache.clear(ACME)
main.answer_cache.clear(RIVAL)
acme_shared_sid = main._sid(main.QueryRequest(question="", session_id="shared-session"), auth.Principal(uid="u_acme", company_id=ACME))
rival_shared_sid = main._sid(main.QueryRequest(question="", session_id="shared-session"), auth.Principal(uid="u_rival", company_id=RIVAL))
session_memory.clear(ACME, acme_shared_sid)
session_memory.clear(RIVAL, rival_shared_sid)
pending_actions.clear(ACME, acme_shared_sid)
pending_actions.clear(RIVAL, rival_shared_sid)

ask("how many Acme Cannula 18G do i have", "u_acme", ACME, "shared-session")
ask("how many Rival Espresso Beans do i have", "u_rival", RIVAL, "shared-session")
acme_follow = ask("order 20 more of that", "u_acme", ACME, "shared-session")
rival_follow = ask("order 20 more of that", "u_rival", RIVAL, "shared-session")

check(
    "acme's pronoun resolved to acme's sku",
    (acme_follow.get("pending_action") or {}).get("barcode"),
    "ACME-1",
)
check(
    "rival's pronoun resolved to rival's sku",
    (rival_follow.get("pending_action") or {}).get("barcode"),
    "RIVAL-1",
)
excludes("acme preview never names the rival product", acme_follow["answer"], "Espresso")
excludes("rival preview never names the acme product", rival_follow["answer"], "Cannula")
pending_actions.clear(ACME, acme_shared_sid)
pending_actions.clear(RIVAL, rival_shared_sid)


print("\n== Swarm pending POs and logs stay inside the caller's workspace ==")
# High-cost, low-stock SKUs so the sweep queues a PO instead of auto-approving.
SWARM_ACME = [
    {"id": "sa1", "barcode": "ACME-SWARM", "name": "Acme Surgical Laser", "stock": 1,
     "min_threshold": 10, "category": "Medical", "cost_price": 500.0, "selling_price": 900.0},
]
SWARM_RIVAL = [
    {"id": "sr1", "barcode": "RIVAL-SWARM", "name": "Rival Roaster Oven", "stock": 1,
     "min_threshold": 10, "category": "Appliances", "cost_price": 400.0, "selling_price": 800.0},
]
testkit.seed(SWARM_ACME, company_id=ACME)
testkit.seed(SWARM_RIVAL, company_id=RIVAL)

acme_headers = testkit.headers(ACME)
rival_headers = testkit.headers(RIVAL)

acme_sweep = client.post("/api/swarm/autopilot", headers=acme_headers)
check("acme autopilot succeeds", acme_sweep.status_code, 200)
acme_pending = acme_sweep.json().get("pending_pos") or {}
check("acme queued at least one PO", len(acme_pending) >= 1, True)
acme_po_id = next(iter(acme_pending))
acme_blob = str(acme_sweep.json())
contains("acme sweep names its own product", acme_blob, "Acme Surgical")
excludes("acme sweep never names the rival product", acme_blob, "Rival")

rival_sweep = client.post("/api/swarm/autopilot", headers=rival_headers)
check("rival autopilot succeeds", rival_sweep.status_code, 200)
rival_pending = rival_sweep.json().get("pending_pos") or {}
check("rival queued at least one PO", len(rival_pending) >= 1, True)
rival_po_id = next(iter(rival_pending))
rival_blob = str(rival_sweep.json())
contains("rival sweep names its own product", rival_blob, "Rival Roaster")
excludes("rival sweep never names the acme product", rival_blob, "Acme")
check("rival's pending map does not contain acme's PO", acme_po_id in rival_pending, False)

acme_logs = client.get("/api/swarm/logs", headers=acme_headers)
rival_logs = client.get("/api/swarm/logs", headers=rival_headers)
check("acme logs succeed", acme_logs.status_code, 200)
check("rival logs succeed", rival_logs.status_code, 200)
acme_logs_blob = str(acme_logs.json())
rival_logs_blob = str(rival_logs.json())
contains("acme logs include acme's product", acme_logs_blob, "Acme Surgical")
excludes("acme logs never include rival", acme_logs_blob, "Rival")
contains("rival logs include rival's product", rival_logs_blob, "Rival Roaster")
excludes("rival logs never include acme", rival_logs_blob, "Acme")
check(
    "acme logs pending_pos are acme's",
    acme_po_id in (acme_logs.json().get("pending_pos") or {}),
    True,
)
check(
    "rival logs do not expose acme's PO",
    acme_po_id in (rival_logs.json().get("pending_pos") or {}),
    False,
)

print("\n== Tenant A cannot approve Tenant B's pending PO ==")
stolen = client.post(
    "/api/swarm/approve_po",
    json={"po_id": acme_po_id},
    headers=rival_headers,
)
check("cross-tenant approve is 404", stolen.status_code, 404)
stolen_blob = stolen.text
excludes("404 body does not leak acme product", stolen_blob, "Acme Surgical")
excludes("404 body does not leak acme cost", stolen_blob, "total_cost")

acme_logs_after = client.get("/api/swarm/logs", headers=acme_headers).json()
check(
    "acme's PO is still pending after the other tenant tried",
    acme_po_id in (acme_logs_after.get("pending_pos") or {}),
    True,
)
own = client.post(
    "/api/swarm/approve_po",
    json={"po_id": acme_po_id},
    headers=acme_headers,
)
check("owner can approve their own PO", own.status_code, 200)
check("owner approval succeeded", (own.json() or {}).get("status"), "APPROVED")


print("\n== Global telemetry is limited to platform super-admins ==")
# These routes report process-wide counters, so even a workspace admin (who can
# self-register freely) must be refused. OFFLINE_MODE would short-circuit the
# role check, so this block talks to the real dependency with stubs.
_saved_offline = auth._OFFLINE
_real_verify = auth._verify
_real_member = auth._is_member
_real_doc = auth._doc
_real_super = auth._is_super_admin
try:
    auth._OFFLINE = False
    tokens = {"viewer-token": "u_viewer", "admin-token": "u_admin", "super-token": "u_super"}
    auth._verify = lambda token: tokens[token]
    auth._is_member = lambda uid, cid: cid == ACME and uid in ("u_viewer", "u_admin")
    auth._is_super_admin = lambda uid: uid == "u_super"

    def _role_doc(*path):
        docs = {
            f"companies/{ACME}/members/u_viewer": {"role": "viewer", "roleId": "viewer"},
            f"companies/{ACME}/members/u_admin": {"role": "admin", "roleId": "admin"},
        }
        return docs.get("/".join(path))

    auth._doc = _role_doc

    viewer_h = {"x-company-id": ACME, "Authorization": "Bearer viewer-token"}
    admin_h = {"x-company-id": ACME, "Authorization": "Bearer admin-token"}
    super_h = {"Authorization": "Bearer super-token"}

    r = client.get("/api/cache/stats", headers=viewer_h)
    check("viewer cannot read cache stats", r.status_code, 403)
    r = client.get("/api/observability/summary", headers=viewer_h)
    check("viewer cannot read observability summary", r.status_code, 403)

    r = client.get("/api/cache/stats", headers=admin_h)
    check("workspace admin cannot read global cache stats", r.status_code, 403)
    r = client.get("/api/observability/summary", headers=admin_h)
    check("workspace admin cannot read global observability summary", r.status_code, 403)

    r = client.get("/api/cache/stats", headers=super_h)
    check("super-admin can read cache stats", r.status_code, 200)
    r = client.get("/api/observability/summary", headers=super_h)
    check("super-admin can read observability summary", r.status_code, 200)
finally:
    auth._OFFLINE = _saved_offline
    auth._verify = _real_verify
    auth._is_member = _real_member
    auth._doc = _real_doc
    auth._is_super_admin = _real_super

# Later assertions still expect the original two-tenant catalogs.
testkit.seed(ACME_PRODUCTS, company_id=ACME)
testkit.seed(RIVAL_PRODUCTS, company_id=RIVAL)


print("\n== The fact layer itself keeps the two apart ==")
check("acme catalog size", len(fact_store.get(ACME).products), 2)
check("rival catalog size", len(fact_store.get(RIVAL).products), 1)
check(
    "selectors read only the snapshot they are given",
    [p.barcode for p in bulk._low(fact_store.get(RIVAL))],
    ["RIVAL-1"],
)
check(
    "so does the setup overview",
    "Acme" in deterministic._setup_overview(fact_store.get(RIVAL)),
    False,
)


print("\n" + "=" * 60)
if _failures:
    print(f"{len(_failures)} FAILURE(S):")
    for f in _failures:
        print(" -", f)
    sys.exit(1)
print("All tenant isolation tests passed.")
