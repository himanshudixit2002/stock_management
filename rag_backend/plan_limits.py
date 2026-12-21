"""Server-side PlanDefinition.limits enforcement.

The Flutter client already refuses creates that would cross a cap, but that
check lives on the device. A modified client can skip it, and the Admin SDK
used by Nova bypasses firestore.rules entirely. This module is the backend
half of the same guard: read the workspace plan, measure usage, and refuse
the write with the same message the app already shows.

Usage is stored on ``companies/{cid}.counts`` so the security rules can
``get()`` it. Companies created before that map existed have no ``counts``
field; those are measured with a collection count and the map is written on
the successful create, so legacy workspaces keep working.
"""

from __future__ import annotations

from typing import Any, Dict, Optional, Tuple

# Keys match PlanLimitKeys in lib/models/company_plan_model.dart.
PRODUCTS = "products"
INVOICES = "invoices"
SALES_ORDERS = "salesOrders"
PURCHASE_ORDERS = "purchaseOrders"
USERS = "users"

COUNTED_COLLECTIONS = {
    PRODUCTS: "products",
    INVOICES: "invoices",
    SALES_ORDERS: "salesOrders",
    PURCHASE_ORDERS: "purchaseOrders",
}

LABELS = {
    USERS: "Team members",
    PRODUCTS: "Products",
    INVOICES: "Invoices",
    SALES_ORDERS: "Sales orders",
    PURCHASE_ORDERS: "Purchase orders",
}

# Seed catalog, used when plans/{id} has not been published. Matches
# PlanCatalog.seedDefaults. An absent key means the tier does not cap it.
SEED_PLANS: Dict[str, Dict[str, Any]] = {
    "starter": {
        "label": "Starter",
        "limits": {
            USERS: 3,
            PRODUCTS: 250,
            INVOICES: 100,
            SALES_ORDERS: 100,
            PURCHASE_ORDERS: 100,
        },
    },
    "growth": {
        "label": "Growth",
        "limits": {
            USERS: 10,
            PRODUCTS: 2000,
            INVOICES: 1000,
            SALES_ORDERS: 1000,
            PURCHASE_ORDERS: 1000,
        },
    },
    "pro": {
        "label": "Pro",
        "limits": {USERS: 50, PRODUCTS: 20000},
    },
    "max": {"label": "MAX Tier", "limits": {}},
}

# Missing plan on a company doc is MAX, matching PlanCatalog.defaultId.
# A lower default would start refusing writes across the existing tenant base.
DEFAULT_PLAN_ID = "max"


class PlanLimitError(Exception):
    """Raised when a create would take the workspace past its cap."""

    def __init__(self, key: str, limit: int, plan_label: str):
        self.key = key
        self.limit = limit
        self.plan_label = plan_label
        self.message = limit_reached_message(key, limit, plan_label)
        super().__init__(self.message)


class PlanLimitUnavailableError(Exception):
    """Raised when plan usage cannot be read safely (fail closed)."""

    def __init__(self, key: str, message: str = ""):
        self.key = key
        self.message = message or (
            f"Could not verify {LABELS.get(key, key)} plan usage right now. "
            "Please retry shortly."
        )
        super().__init__(self.message)


def limit_reached_message(key: str, limit: int, plan_label: str) -> str:
    label = LABELS.get(key, key)
    return (
        f"{label} limit reached. The {plan_label} plan allows {limit}. "
        "Ask your platform administrator to raise the limit or move this "
        "workspace to a higher plan."
    )


def _as_int(value: Any) -> Optional[int]:
    if isinstance(value, bool) or value is None:
        return None
    if isinstance(value, (int, float)):
        return int(value)
    return None


def _limits_from(raw: Any) -> Dict[str, int]:
    if not isinstance(raw, dict):
        return {}
    out: Dict[str, int] = {}
    for key, value in raw.items():
        number = _as_int(value)
        if isinstance(key, str) and number is not None:
            out[key] = number
    return out


def _company_ref(client, company_id: str):
    return client.collection("companies").document(company_id)


def read_company(client, company_id: str) -> Dict[str, Any]:
    snap = _company_ref(client, company_id).get()
    data = snap.to_dict() if snap is not None else None
    return dict(data or {})


def _plan_id(company: Dict[str, Any]) -> str:
    plan = company.get("plan")
    if isinstance(plan, dict):
        plan_id = plan.get("planId")
        if isinstance(plan_id, str) and plan_id:
            return plan_id
    return DEFAULT_PLAN_ID


def _catalog_entry(client, plan_id: str) -> Dict[str, Any]:
    try:
        snap = client.collection("plans").document(plan_id).get()
        data = snap.to_dict() if snap is not None else None
        if data:
            seed = SEED_PLANS.get(plan_id, SEED_PLANS[DEFAULT_PLAN_ID])
            return {
                "label": data.get("label") or seed.get("label") or plan_id,
                "limits": _limits_from(data.get("limits")),
            }
    except Exception:
        pass
    if plan_id in SEED_PLANS:
        return dict(SEED_PLANS[plan_id])
    # Unknown ids fall back to MAX, matching PlanCatalog.byId.
    return dict(SEED_PLANS[DEFAULT_PLAN_ID])


def effective_limit(
    client, company: Dict[str, Any], key: str
) -> Tuple[Optional[int], str]:
    """Return (cap or None if unlimited, plan label)."""
    plan_id = _plan_id(company)
    entry = _catalog_entry(client, plan_id)
    label = str(entry.get("label") or plan_id)
    limits = dict(entry.get("limits") or {})
    plan = company.get("plan") if isinstance(company.get("plan"), dict) else {}
    overrides = _limits_from(plan.get("limitOverrides") if plan else None)
    if key in overrides:
        override = overrides[key]
        if override < 0:
            return None, label
        limits[key] = override
    cap = limits.get(key)
    if cap is None or cap <= 0:
        return None, label
    return cap, label


def stored_count(company: Dict[str, Any], key: str) -> Optional[int]:
    counts = company.get("counts")
    if not isinstance(counts, dict) or key not in counts:
        return None
    return _as_int(counts.get(key))


def collection_count(client, company_id: str, key: str) -> int:
    collection = COUNTED_COLLECTIONS[key]
    col = _company_ref(client, company_id).collection(collection)
    try:
        result = col.count().get()
        # google-cloud-firestore: AggregationQuery.get() -> [[AggregationResult]]
        if result and result[0]:
            value = getattr(result[0][0], "value", result[0][0])
            number = _as_int(value)
            if number is not None:
                return number
    except Exception:
        pass
    try:
        return sum(1 for _ in col.stream())
    except Exception as exc:
        raise PlanLimitUnavailableError(key) from exc


def current_usage(client, company_id: str, company: Dict[str, Any], key: str) -> int:
    """Usage for [key]. Missing ``counts`` falls back to a live collection count.

    When a stored counter exists, the live count still wins if it is higher, so
    a tampered or stale counter cannot open a hole the documents themselves
    would close.
    """
    live = collection_count(client, company_id, key)
    stored = stored_count(company, key)
    if stored is None:
        return live
    return stored if stored > live else live


def evaluate_create(
    client, company_id: str, key: str, adding: int = 1
) -> Dict[str, Any]:
    """Decide whether [adding] creates of [key] are allowed.

    Never raises for a missing company or a missing ``counts`` map: those are
    treated as the uncapped default tier and a live collection count.
    """
    adding = max(1, int(adding))
    company = read_company(client, company_id)
    limit, label = effective_limit(client, company, key)
    current = current_usage(client, company_id, company, key)
    allowed = limit is None or (current + adding) <= limit
    message = None
    if not allowed:
        message = limit_reached_message(key, int(limit), label)
    return {
        "allowed": allowed,
        "current": current,
        "adding": adding,
        "next": current + adding,
        "limit": limit,
        "plan_label": label,
        "message": message,
        "company": company,
        "had_counts": stored_count(company, key) is not None,
    }


def enforce_create(client, company_id: str, key: str, adding: int = 1) -> Dict[str, Any]:
    """Raise PlanLimitError when the create would breach the cap."""
    decision = evaluate_create(client, company_id, key, adding=adding)
    if not decision["allowed"]:
        raise PlanLimitError(key, int(decision["limit"]), decision["plan_label"])
    return decision


def usage_write(company: Dict[str, Any], key: str, next_count: int) -> Dict[str, Any]:
    """Dotted-path company-doc patch so sibling keys in ``counts`` are never clobbered."""
    return {f"counts.{key}": max(0, int(next_count))}


def usage_increment_patch(
    company: Dict[str, Any], key: str, live_count: int, adding: int = 1
) -> Dict[str, Any]:
    """Atomic increment when stored counter is reliable, else dotted-path rebase."""
    stored = stored_count(company, key)
    if stored is not None and stored >= live_count:
        try:
            from firebase_admin import firestore

            return {f"counts.{key}": firestore.Increment(adding)}
        except Exception:
            return {f"counts.{key}": stored + adding}
    return {f"counts.{key}": max(live_count, stored or 0) + adding}


def record_usage(client, company_id: str, key: str, next_count: int, company=None) -> None:
    ref = _company_ref(client, company_id)
    patch = usage_write(company or {}, key, next_count)
    try:
        ref.update(patch)
    except Exception:
        ref.set({"counts": {key: max(0, int(next_count))}}, merge=True)


def guard_create(client, company_id: str, key: str, adding: int = 1) -> Optional[str]:
    """Return a user-facing error, or None when the create may proceed."""
    try:
        enforce_create(client, company_id, key, adding=adding)
        return None
    except (PlanLimitError, PlanLimitUnavailableError) as exc:
        return exc.message
