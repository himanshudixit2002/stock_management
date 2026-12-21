"""
Request authentication.

The service previously trusted the `x-company-id` header on its own. The client
was already attaching a Firebase ID token — it was simply never verified — so a
request carrying nothing but a company id was answered in full. Every Firestore
read here is scoped by that id, which made any tenant's inventory readable, and
the write endpoints reachable, by anyone who knew or guessed one.

Membership is checked against `companies/{cid}/members/{uid}` rather than
`users/{uid}.companyId`. That collection is the same server-side record the
Firestore security rules use (`hasMemberDoc()`), and it is written by trusted
paths only; `companyMemberships` on the user document is client-written and a
user may legitimately belong to several workspaces.

Membership alone is not enough to *write*. Everything here goes through the
Firebase Admin SDK, which bypasses `firestore.rules` entirely, so a route that
only proved membership handed every member the write powers the rules spend
hundreds of lines withholding: a viewer denied `canStockIn` in the app could ask
the assistant to add 500 units and have it succeed. `require_permission` mirrors
the rules' own `hasPermission()` so the two agree on who may change what.
"""

import os
import re
import secrets
import time
from collections import defaultdict, deque
from dataclasses import dataclass
from typing import Any, Deque, Dict, Optional, Tuple

from fastapi import Header, HTTPException, Request

# Set OFFLINE_MODE=1 (local development only) to bypass verification. Never set
# this on Cloud Run — it disables the check this module exists to perform.
_OFFLINE = os.getenv("OFFLINE_MODE") == "1"

_MEMBER_CACHE_TTL_SECONDS = 300
_member_cache: Dict[str, float] = {}

# Deliberately far shorter than the membership TTL. A stale *membership* only
# delays a removal; a stale *permission* map would keep granting a write power
# that was just revoked, so this is the one thing worth re-reading often.
_PERMISSION_CACHE_TTL_SECONDS = 30
_permission_cache: Dict[str, Tuple[float, Dict[str, bool]]] = {}

_COMPANY_STATUS_TTL_SECONDS = 30
_company_status_cache: Dict[str, Tuple[float, str]] = {}

_COMPANY_ID_RE = re.compile(r"^[A-Za-z0-9_-]{1,128}$")

_MAX_CACHE_ENTRIES = 2000


def _prune_cache(cache: Dict[str, Any], ttl: float, now: float, ts_of) -> None:
    """Drop expired entries, then oldest if still above _MAX_CACHE_ENTRIES."""
    if len(cache) <= _MAX_CACHE_ENTRIES:
        return
    expired = [k for k, v in cache.items() if now - ts_of(v) >= ttl]
    for k in expired:
        del cache[k]
    if len(cache) > _MAX_CACHE_ENTRIES:
        oldest = sorted(cache.items(), key=lambda kv: ts_of(kv[1]))
        for k, _ in oldest[: len(cache) - _MAX_CACHE_ENTRIES]:
            del cache[k]


def _bearer(authorization: Optional[str]) -> str:
    if not authorization:
        raise HTTPException(
            status_code=401,
            detail={
                "error": "missing_token",
                "message": "This endpoint requires a signed-in user.",
            },
        )
    parts = authorization.split(None, 1)
    if len(parts) != 2 or parts[0].lower() != "bearer" or not parts[1].strip():
        raise HTTPException(
            status_code=401,
            detail={"error": "malformed_token", "message": "Malformed Authorization header."},
        )
    return parts[1].strip()


def _verify(token: str) -> str:
    """Returns the uid, or raises 401. Never leaks the verifier's message."""
    try:
        from firebase_admin import auth as fb_auth
        import inventory_db  # noqa: F401  — ensures initialize_app has run
        decoded = fb_auth.verify_id_token(token)
    except Exception:
        raise HTTPException(
            status_code=401,
            detail={"error": "invalid_token", "message": "Sign in again and retry."},
        )
    uid = decoded.get("uid") or decoded.get("user_id")
    if not uid:
        raise HTTPException(
            status_code=401,
            detail={"error": "invalid_token", "message": "Sign in again and retry."},
        )
    return uid


def _is_super_admin(uid: str) -> bool:
    """Whether ``superAdmins/{uid}`` exists.

    The document's contents are irrelevant — matching firestore.rules'
    ``isSuperAdmin()``, existence is the grant. Fails closed when Firestore
    cannot be reached.
    """
    if not uid:
        return False
    try:
        from inventory_db import db_firestore
    except Exception:
        db_firestore = None
    if db_firestore is None:
        return False
    try:
        snap = db_firestore.collection("superAdmins").document(uid).get()
    except Exception:
        return False
    return bool(getattr(snap, "exists", False))


def _is_workspace_admin(uid: str, company_id: str) -> bool:
    """Whether this member is an admin/owner of ``company_id``.

    Role is read from ``companies/{cid}/members/{uid}``, never from the user's
    active-workspace fields, so admin in A does not become admin in B.
    """
    member = _doc("companies", company_id, "members", uid)
    if not member:
        return False
    return str(member.get("role") or "") in ("admin", "owner")


def _is_member(uid: str, company_id: str) -> bool:
    """Whether `companies/{company_id}/members/{uid}` exists.

    Cached briefly: this runs on every request, and membership changes rarely.
    A removed member keeps access for at most the TTL.
    """
    key = f"{company_id}/{uid}"
    now = time.time()
    hit = _member_cache.get(key)
    if hit is not None and now - hit < _MEMBER_CACHE_TTL_SECONDS:
        return True

    try:
        from inventory_db import db_firestore
    except Exception:
        db_firestore = None
    if db_firestore is None:
        # No Firestore means membership cannot be established. Failing closed is
        # the only safe answer — failing open is the bug this file fixes.
        return False

    try:
        snap = (
            db_firestore.collection("companies")
            .document(company_id)
            .collection("members")
            .document(uid)
            .get()
        )
    except Exception:
        return False

    if snap.exists:
        _prune_cache(_member_cache, _MEMBER_CACHE_TTL_SECONDS, now, lambda v: v)
        _member_cache[key] = now
        return True
    return False


def _doc(*path: str) -> Optional[Dict[str, Any]]:
    """Reads one Firestore document, or None if it is missing/unreachable."""
    try:
        from inventory_db import db_firestore
    except Exception:
        return None
    if db_firestore is None:
        return None
    try:
        ref = db_firestore.collection(path[0]).document(path[1])
        for i in range(2, len(path), 2):
            ref = ref.collection(path[i]).document(path[i + 1])
        snap = ref.get()
    except Exception:
        return None
    return snap.to_dict() if snap.exists else None


def _permissions_for(uid: str, company_id: str) -> Dict[str, bool]:
    """The caller's effective permission map, mirroring rules' hasPermission().

    Resolution order matches `firestore.rules` and `TenantAccess.java`:

      1. role/roleId come from `companies/{cid}/members/{uid}` (never the
         user's active-workspace fields on `users/{uid}`, which bleed across
         tenants when a caller is admin in A and viewer in B);
      2. role 'admin'/'owner' short-circuits to everything;
      3. otherwise the role document at `companies/{cid}/roles/{roleId}`;
      4. per-user overrides on `users/{uid}` apply only when scoped to
         `company_id` (or legacy single-workspace accounts) and override in
         both directions (`False` revokes a role grant).

    An unreadable document yields no permissions so a Firestore hiccup denies
    writes instead of allowing them.
    """
    key = f"{company_id}/{uid}"
    now = time.time()
    hit = _permission_cache.get(key)
    if hit is not None and now - hit[0] < _PERMISSION_CACHE_TTL_SECONDS:
        return hit[1]

    member = _doc("companies", company_id, "members", uid)
    resolved: Dict[str, bool] = {}

    if not member:
        return resolved

    role = str(member.get("role") or "")
    if role in ("admin", "owner"):
        resolved["*"] = True
    else:
        role_id = str(member.get("roleId") or "")
        if role_id:
            role_doc = _doc("companies", company_id, "roles", role_id) or {}
            granted = role_doc.get("permissions")
            if isinstance(granted, dict):
                for k, v in granted.items():
                    if v is True:
                        resolved[str(k)] = True
        user = _doc("users", uid) or {}
        scope = str(user.get("permissionsCompanyId") or "")
        memberships = user.get("companyMemberships")
        overrides_apply = scope == company_id or (
            scope == "" and (not isinstance(memberships, list) or len(memberships) <= 1)
        )
        overrides = user.get("permissions")
        if overrides_apply and isinstance(overrides, dict):
            for k, v in overrides.items():
                if v is True:
                    resolved[str(k)] = True
                else:
                    resolved.pop(str(k), None)

    _prune_cache(_permission_cache, _PERMISSION_CACHE_TTL_SECONDS, now, lambda v: v[0])
    _permission_cache[key] = (now, resolved)
    return resolved


@dataclass(frozen=True)
class Principal:
    """Who is calling, and which workspace they proved access to."""

    uid: str
    company_id: str

    def has(self, permission: str) -> bool:
        if _OFFLINE:
            return True
        granted = _permissions_for(self.uid, self.company_id)
        return granted.get("*", False) or granted.get(permission, False)

    def granted(self) -> set:
        """The permission keys this caller holds, for passing into the agent.

        `'*'` means admin/owner. Offline development returns `'*'` so the local
        loop is not blocked by a check it cannot perform.
        """
        if _OFFLINE:
            return {"*"}
        return set(_permissions_for(self.uid, self.company_id).keys())


def _validate_company_id(x_company_id: Optional[str]) -> str:
    company_id = (x_company_id or "").strip()
    if not company_id or company_id == "default":
        raise HTTPException(
            status_code=400,
            detail={
                "error": "company_id_required",
                "message": "No workspace was identified for this request.",
            },
        )
    if not _COMPANY_ID_RE.match(company_id):
        raise HTTPException(
            status_code=400,
            detail={
                "error": "invalid_company_id",
                "message": "Invalid workspace identifier.",
            },
        )
    return company_id


def _company_status(company_id: str) -> str:
    """Return workspace status ('active' when absent/legacy)."""
    now = time.time()
    hit = _company_status_cache.get(company_id)
    if hit is not None and now - hit[0] < _COMPANY_STATUS_TTL_SECONDS:
        return hit[1]
    doc = _doc("companies", company_id)
    raw = str((doc or {}).get("status") or "").strip().lower()
    status = raw or "active"
    _prune_cache(_company_status_cache, _COMPANY_STATUS_TTL_SECONDS, now, lambda v: v[0])
    _company_status_cache[company_id] = (now, status)
    return status


def ensure_company_active(company_id: str) -> None:
    """Reject mutations against suspended/inactive/deleted workspaces."""
    if _OFFLINE:
        return
    status = _company_status(company_id)
    if status != "active":
        raise HTTPException(
            status_code=403,
            detail={
                "error": "company_inactive",
                "message": "This workspace is not active.",
            },
        )


async def verified_principal(
    authorization: Optional[str] = Header(None),
    x_company_id: Optional[str] = Header(None, alias="x-company-id"),
) -> Principal:
    """FastAPI dependency: the verified caller and the workspace they may act on."""
    company_id = _validate_company_id(x_company_id)

    if _OFFLINE:
        return Principal(uid="offline", company_id=company_id)

    uid = _verify(_bearer(authorization))
    if not _is_member(uid, company_id):
        # 403, not 404: the caller is authenticated, just not a member. The
        # message deliberately does not confirm whether the workspace exists.
        raise HTTPException(
            status_code=403,
            detail={
                "error": "not_a_member",
                "message": "You do not have access to this workspace.",
            },
        )
    return Principal(uid=uid, company_id=company_id)


async def verified_company_id(
    authorization: Optional[str] = Header(None),
    x_company_id: Optional[str] = Header(None, alias="x-company-id"),
) -> str:
    """FastAPI dependency: the company id this request is allowed to act on.

    Read-only routes only. Anything that writes should depend on
    [require_permission] instead, so the permission the app enforces client-side
    is enforced here too.
    """
    principal = await verified_principal(authorization, x_company_id)
    return principal.company_id


def require_permission(permission: str):
    """Dependency factory: membership *and* [permission], returning the company id.

    Use on every mutating route. `permission` is one of the same
    `AppPermissions` keys the Flutter client uses (e.g. 'canStockIn'), so the
    grant being checked is literally the one an admin toggled in the app.
    """

    # Named for what it returns and what it additionally proves. The name is
    # load-bearing: test_auth walks the routes and identifies an authenticated
    # one by the dependency's name, so an opaque `_dependency` would read as an
    # open route.
    async def verified_company_id_with_permission(
        request: Request,
        authorization: Optional[str] = Header(None),
        x_company_id: Optional[str] = Header(None, alias="x-company-id"),
    ) -> str:
        principal = await verified_principal(authorization, x_company_id)
        ensure_company_active(principal.company_id)
        if not principal.has(permission):
            raise HTTPException(
                status_code=403,
                detail={
                    "error": "permission_denied",
                    "permission": permission,
                    "message": (
                        "Your role does not allow this change. Ask an admin for "
                        "the required permission."
                    ),
                },
            )
        request.state.principal = principal
        return principal.company_id

    return verified_company_id_with_permission


# ---------------------------------------------------------------------------
# Rate limiting
# ---------------------------------------------------------------------------

_RATE_LIMIT_WINDOW_SECONDS = 60
_RATE_LIMIT_MAX_REQUESTS = int(os.getenv("RATE_LIMIT_PER_MINUTE", "30"))
_hits: Dict[str, Deque[float]] = defaultdict(deque)


def rate_limit(company_id: str) -> None:
    """Rejects a company that exceeds the per-minute budget.

    In-memory, so the budget is **per Cloud Run instance** — as the service
    scales out the effective ceiling rises. This is a cost guard against a
    runaway loop, not a quota; real enforcement needs shared state.
    """
    now = time.time()
    cutoff = now - _RATE_LIMIT_WINDOW_SECONDS
    if company_id not in _hits and len(_hits) > _MAX_CACHE_ENTRIES:
        stale = [k for k, dq in _hits.items() if not dq or dq[-1] < cutoff]
        for k in stale:
            del _hits[k]
    window = _hits[company_id]
    while window and window[0] < cutoff:
        window.popleft()
    if len(window) >= _RATE_LIMIT_MAX_REQUESTS:
        raise HTTPException(
            status_code=429,
            detail={
                "error": "rate_limited",
                "message": "Too many requests. Wait a moment and try again.",
            },
        )
    window.append(now)


async def require_super_admin(
    authorization: Optional[str] = Header(None),
    x_company_id: Optional[str] = Header(None, alias="x-company-id"),
) -> Principal:
    """Gate for process-wide telemetry that spans every tenant.

    Workspace admins can self-register freely, so global cache counters, token
    usage, and USD cost are restricted to platform super-admins
    (``superAdmins/{uid}``) or a valid ``METRICS_TOKEN`` bearer token.
    """
    if _OFFLINE:
        company_id = (x_company_id or "").strip() or "offline"
        return Principal(uid="offline", company_id=company_id)

    token = _bearer(authorization)
    expected = os.environ.get("METRICS_TOKEN", "").strip()
    if expected and secrets.compare_digest(token, expected):
        return Principal(uid="metrics_scraper", company_id="*")

    uid = _verify(token)
    if not _is_super_admin(uid):
        raise HTTPException(
            status_code=403,
            detail={
                "error": "super_admin_required",
                "message": "Global telemetry is limited to platform super-admins.",
            },
        )
    company_id = (x_company_id or "").strip() or "*"
    return Principal(uid=uid, company_id=company_id)


async def verified_metrics_scrape(
    authorization: Optional[str] = Header(None),
) -> None:
    """Gate for the Prometheus scrape endpoint.

    Not a Firebase token: a scraper is a machine with no user behind it, so this
    is a shared secret in ``METRICS_TOKEN``.

    It fails closed in both directions. With no token configured the endpoint is
    refused outright rather than served openly — on Cloud Run the service URL is
    public, and "metrics are only internal" is an assumption about a network
    boundary that is not there. And the comparison is constant-time, because a
    fixed secret compared with ``==`` leaks its prefix to anyone patient.
    """
    expected = os.environ.get("METRICS_TOKEN", "").strip()
    if not expected:
        raise HTTPException(
            status_code=404,
            detail={
                "error": "metrics_disabled",
                "message": "Metrics are not exposed on this deployment.",
            },
        )
    if not secrets.compare_digest(_bearer(authorization), expected):
        raise HTTPException(
            status_code=401,
            detail={"error": "unauthorized", "message": "Invalid metrics token."},
        )


async def verified_company_id_rate_limited(
    authorization: Optional[str] = Header(None),
    x_company_id: Optional[str] = Header(None, alias="x-company-id"),
) -> str:
    """[verified_company_id] plus the per-company budget, for model-calling routes."""
    company_id = await verified_company_id(authorization, x_company_id)
    rate_limit(company_id)
    return company_id


async def verified_principal_rate_limited(
    authorization: Optional[str] = Header(None),
    x_company_id: Optional[str] = Header(None, alias="x-company-id"),
) -> Principal:
    """[verified_principal] plus the per-company budget.

    For the chat routes, which need the caller's identity as well as the
    workspace: the agent can execute writes, and it has to know what this
    particular caller is allowed to change.
    """
    principal = await verified_principal(authorization, x_company_id)
    rate_limit(principal.company_id)
    return principal
