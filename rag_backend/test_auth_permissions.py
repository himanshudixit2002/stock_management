"""Permission gating for the assistant's write path.

Everything this service writes goes through the Firebase Admin SDK, which
bypasses firestore.rules entirely. These tests pin the two halves of the guard
that replaces the rules here:

  * `_permissions_for` resolves a caller's grants the same way the rules'
    `hasPermission()` does (admin/owner short-circuit, then the role document,
    then per-user overrides);
  * `may_run_tool` refuses a write tool the caller has no grant for, and fails
    closed when the grants could not be read at all.

Run with:  rag_backend/venv/bin/python -m pytest rag_backend/test_auth_permissions.py -q
"""

import auth
import nodes


def _reset_cache():
    auth._permission_cache.clear()


def _with_docs(monkeypatch, docs):
    """Stubs auth._doc so no Firestore is needed."""
    def fake_doc(*path):
        return docs.get("/".join(path))

    monkeypatch.setattr(auth, "_doc", fake_doc)
    _reset_cache()


def test_admin_role_short_circuits_to_everything(monkeypatch):
    _with_docs(
        monkeypatch,
        {"companies/c1/members/u1": {"role": "admin", "roleId": "admin"}},
    )
    assert auth.Principal(uid="u1", company_id="c1").has("canStockIn")
    assert auth.Principal(uid="u1", company_id="c1").has("canCreatePurchaseOrders")


def test_owner_role_short_circuits_to_everything(monkeypatch):
    _with_docs(
        monkeypatch,
        {"companies/c1/members/u1": {"role": "owner", "roleId": "owner"}},
    )
    assert auth.Principal(uid="u1", company_id="c1").has("canAdjustStock")


def test_viewer_is_denied_writes(monkeypatch):
    _with_docs(
        monkeypatch,
        {
            "companies/c1/members/u2": {"role": "viewer", "roleId": "viewer"},
            "companies/c1/roles/viewer": {
                "permissions": {"canViewProducts": True, "canStockIn": False}
            },
        },
    )
    principal = auth.Principal(uid="u2", company_id="c1")
    assert principal.has("canViewProducts")
    assert not principal.has("canStockIn")
    assert not principal.has("canAdjustStock")


def test_role_document_grants_are_honoured(monkeypatch):
    _with_docs(
        monkeypatch,
        {
            "companies/c1/members/u3": {"role": "staff", "roleId": "custom"},
            "companies/c1/roles/custom": {"permissions": {"canStockIn": True}},
        },
    )
    principal = auth.Principal(uid="u3", company_id="c1")
    assert principal.has("canStockIn")
    assert not principal.has("canCreatePurchaseOrders")


def test_per_user_override_grants(monkeypatch):
    _with_docs(
        monkeypatch,
        {
            "companies/c1/members/u4": {"role": "staff", "roleId": "viewer"},
            "users/u4": {
                "permissionsCompanyId": "c1",
                "permissions": {"canAdjustStock": True},
            },
            "companies/c1/roles/viewer": {"permissions": {}},
        },
    )
    assert auth.Principal(uid="u4", company_id="c1").has("canAdjustStock")


def test_per_user_override_revokes_role_grant(monkeypatch):
    _with_docs(
        monkeypatch,
        {
            "companies/c1/members/u4": {"role": "staff", "roleId": "editor"},
            "users/u4": {
                "permissionsCompanyId": "c1",
                "permissions": {"canAdjustStock": False},
            },
            "companies/c1/roles/editor": {"permissions": {"canAdjustStock": True, "canStockIn": True}},
        },
    )
    principal = auth.Principal(uid="u4", company_id="c1")
    assert not principal.has("canAdjustStock")
    assert principal.has("canStockIn")


def test_override_does_not_bleed_across_companies(monkeypatch):
    _with_docs(
        monkeypatch,
        {
            "companies/c1/members/u4": {"role": "staff", "roleId": "viewer"},
            "companies/c2/members/u4": {"role": "staff", "roleId": "viewer"},
            "users/u4": {
                "permissionsCompanyId": "c1",
                "permissions": {"canAdjustStock": True},
            },
            "companies/c1/roles/viewer": {"permissions": {}},
            "companies/c2/roles/viewer": {"permissions": {}},
        },
    )
    assert auth.Principal(uid="u4", company_id="c1").has("canAdjustStock")
    assert not auth.Principal(uid="u4", company_id="c2").has("canAdjustStock")


def test_admin_in_one_company_is_not_admin_in_another(monkeypatch):
    _with_docs(
        monkeypatch,
        {
            "users/u1": {"role": "admin", "roleId": "admin", "companyId": "c1"},
            "companies/c1/members/u1": {"role": "admin", "roleId": "admin"},
            "companies/c2/members/u1": {"role": "staff", "roleId": "viewer"},
            "companies/c2/roles/viewer": {"permissions": {"canViewProducts": True}},
        },
    )
    assert auth.Principal(uid="u1", company_id="c1").has("canAdjustStock")
    assert not auth.Principal(uid="u1", company_id="c2").has("canAdjustStock")
    assert auth.Principal(uid="u1", company_id="c2").has("canViewProducts")


def test_missing_user_document_grants_nothing(monkeypatch):
    _with_docs(monkeypatch, {"users/ghost": {"role": "admin", "roleId": "admin"}})
    principal = auth.Principal(uid="ghost", company_id="c1")
    assert not principal.has("canStockIn")
    assert principal.granted() == set()


def test_permissions_are_scoped_per_company(monkeypatch):
    # The same uid, admin in one workspace and a viewer in another. Caching must
    # not let the first answer stand in for the second.
    _with_docs(
        monkeypatch,
        {
            "companies/c1/members/u5": {"role": "staff", "roleId": "r"},
            "companies/c2/members/u5": {"role": "staff", "roleId": "r"},
            "companies/c1/roles/r": {"permissions": {"canStockIn": True}},
            "companies/c2/roles/r": {"permissions": {}},
        },
    )
    assert auth.Principal(uid="u5", company_id="c1").has("canStockIn")
    assert not auth.Principal(uid="u5", company_id="c2").has("canStockIn")


# --- the tool-level guard --------------------------------------------------


def test_read_tools_need_no_permission():
    assert nodes.may_run_tool("get_product", set())
    assert nodes.may_run_tool("inventory_summary", None)


def test_write_tools_require_their_grant():
    assert not nodes.may_run_tool("update_stock", {"canViewProducts"})
    assert nodes.may_run_tool("update_stock", {"canAdjustStock"})
    assert nodes.may_run_tool("create_purchase_order", {"canCreatePurchaseOrders"})
    assert not nodes.may_run_tool("create_purchase_order", {"canAdjustStock"})


def test_admin_wildcard_runs_any_tool():
    for tool in nodes.WRITE_TOOL_PERMISSIONS:
        assert nodes.may_run_tool(tool, {"*"})


def test_unknown_permissions_fail_closed():
    # None means "could not be established" — writes must be refused, not
    # allowed, so a Firestore hiccup cannot open the write path.
    for tool in nodes.WRITE_TOOL_PERMISSIONS:
        assert not nodes.may_run_tool(tool, None)


def test_every_write_tool_has_a_permission():
    # A new write tool with no mapping would silently need no permission.
    assert set(nodes.WRITE_TOOL_NAMES) == set(nodes.WRITE_TOOL_PERMISSIONS)


def _http_as(monkeypatch, uid, memberships, grants_by_company):
    """Call the API as a verified member whose grants we control.

    OFFLINE_MODE is left off so Principal.has actually consults the grant map.
    """
    from fastapi.testclient import TestClient
    import main

    monkeypatch.setattr(auth, "_OFFLINE", False)
    monkeypatch.setattr(auth, "_verify", lambda token: uid)
    monkeypatch.setattr(
        auth, "_is_member", lambda caller, cid: caller == uid and cid in memberships
    )
    monkeypatch.setattr(
        auth,
        "_permissions_for",
        lambda caller, cid: dict(grants_by_company.get(cid) or {}),
    )
    auth._member_cache.clear()
    auth._permission_cache.clear()
    return TestClient(main.app, raise_server_exceptions=False)


def test_viewer_cannot_run_mutating_swarm_endpoints(monkeypatch):
    client = _http_as(
        monkeypatch,
        uid="viewer-1",
        memberships={"tenant_a"},
        grants_by_company={"tenant_a": {"canViewProducts": True}},
    )
    headers = {"x-company-id": "tenant_a", "Authorization": "Bearer t"}
    assert client.post("/api/swarm/autopilot", headers=headers).status_code == 403
    assert (
        client.post(
            "/api/swarm/trigger",
            headers=headers,
            json={"event_name": "LOW_STOCK_TRIGGER", "payload": {}},
        ).status_code
        == 403
    )
    assert (
        client.post(
            "/api/swarm/approve_po", headers=headers, json={"po_id": "PO-x"}
        ).status_code
        == 403
    )


def test_create_grant_cannot_approve_a_purchase_order(monkeypatch):
    client = _http_as(
        monkeypatch,
        uid="buyer-1",
        memberships={"tenant_a"},
        grants_by_company={"tenant_a": {"canCreatePurchaseOrders": True}},
    )
    headers = {"x-company-id": "tenant_a", "Authorization": "Bearer t"}
    denied = client.post(
        "/api/swarm/approve_po", headers=headers, json={"po_id": "PO-x"}
    )
    assert denied.status_code == 403
    assert denied.json()["detail"]["permission"] == "canApprovePurchaseOrders"


def test_regular_viewer_cannot_read_global_telemetry(monkeypatch):
    from fastapi.testclient import TestClient
    import main

    monkeypatch.setattr(auth, "_OFFLINE", False)
    monkeypatch.setattr(auth, "_verify", lambda token: "viewer-1")
    monkeypatch.setattr(auth, "_is_member", lambda uid, cid: uid == "viewer-1" and cid == "tenant_a")
    monkeypatch.setattr(auth, "_is_super_admin", lambda uid: False)
    monkeypatch.setattr(auth, "_is_workspace_admin", lambda uid, cid: False)
    client = TestClient(main.app, raise_server_exceptions=False)
    headers = {"x-company-id": "tenant_a", "Authorization": "Bearer t"}
    assert client.get("/api/cache/stats", headers=headers).status_code == 403
    assert client.get("/api/observability/summary", headers=headers).status_code == 403
