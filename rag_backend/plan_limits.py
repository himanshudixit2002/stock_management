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

import time
from typing import Any, Dict, FrozenSet, Optional, Tuple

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

# One, and many, in the words of the app (``PlanLimitKeys.inWords``).
WORDS = {
    USERS: ("person", "people"),
    PRODUCTS: ("product", "products"),
    INVOICES: ("bill", "bills"),
    SALES_ORDERS: ("customer order", "customer orders"),
    PURCHASE_ORDERS: ("list to a supplier", "lists to suppliers"),
}

# Seed catalog, used when plans/{id} has not been published. Matches
# PlanCatalog.seedDefaults (test_platform.py compares them). An absent key means the tier
# does not cap it. ``locked`` names only the features this server spends money on.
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
        "locked": ["aiAssistant", "billPhotos"],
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
        "locked": ["aiAssistant", "billPhotos"],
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


class PlanLimitUnavailableError(Exception):
    """Raised when plan usage cannot be read safely (fail closed)."""

    def __init__(self, key: str, message: str = ""):
        self.key = key
        self.message = message or f"I could not count your {WORDS.get(key, (key, key))[1]} right now, so nothing was added. Try again in a minute."
        super().__init__(self.message)


def in_words(key: str, count: int) -> str:
    """``250 products``, ``1 bill``, ``no people``."""
    one, many = WORDS.get(key, (key, key))
    return f"{count or 'no'} {one if count == 1 else many}"


def limit_reached_message(key: str, limit: int, plan_label: str) -> str:
    """As the app says it (``PlanLimitException``). Without a plan there is only what was agreed
    with this one shop."""
    most = in_words(key, limit)
    if not plan_label:
        return f"Your shop can have {most}{', and no more' if limit else ''}. Ask support if you need more."
    return f"Your {plan_label} plan has room for {most}. Ask support for a bigger plan."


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


def _is_over(plan: Dict[str, Any]) -> bool:
    """Its trial has ended, or it was cancelled."""
    ends = plan.get("trialEndsAt")
    return plan.get("status") == "cancelled" or (hasattr(ends, "timestamp") and ends.timestamp() < time.time())


def _plan_id(company: Dict[str, Any]) -> str:
    """The plan that counts now. As ``planIdOf`` in the rules: one that is over leads to the
    plan that was chosen for afterwards, if one was."""
    plan = company.get("plan")
    if isinstance(plan, dict):
        after = plan.get("afterPlanId")
        if isinstance(after, str) and after and _is_over(plan):
            return after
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
                "locked": [one for one in data.get("lockedFeatures") or [] if isinstance(one, str)],
            }
    except Exception:
        pass
    if plan_id in SEED_PLANS:
        return dict(SEED_PLANS[plan_id])
    # Unknown ids fall back to MAX, matching PlanCatalog.byId.
    return dict(SEED_PLANS[DEFAULT_PLAN_ID])


def _platform_says(client) -> Dict[str, Any]:
    """``publicConfig/platform``, or nothing when it cannot be read: then all is as if nobody had
    said anything."""
    try:
        return client.collection("publicConfig").document("platform").get().to_dict() or {}
    except Exception:
        return {}


def _is_free(said: Dict[str, Any]) -> bool:
    return said.get("freeForAll") is not False


def free_for_all(client) -> bool:
    """Everything is free for everyone, so no plan locks or limits anything. It is so until the
    platform says otherwise (``publicConfig/platform``), as in the rules (``isFreeForAll``) and
    the app (``PlatformConfig.freeForAll``)."""
    return _is_free(_platform_says(client))


def _flags(raw: Any) -> Dict[str, bool]:
    return {key: on for key, on in raw.items() if isinstance(on, bool)} if isinstance(raw, dict) else {}


def closed(client, company: Dict[str, Any]) -> FrozenSet[str]:
    """The features this company does not have, by the names the app uses. As
    ``CompanyPlan.allowsFeature``: what was said for it alone goes first, then what is switched off
    for all shops, and only then its plan, which says nothing while everything is free."""
    said = _platform_says(client)
    plan = company.get("plan") if isinstance(company.get("plan"), dict) else {}
    own = _flags(plan.get("featureOverrides"))
    shut = {one for one, on in _flags(said.get("features")).items() if not on}
    if not _is_free(said):
        shut |= set(_catalog_entry(client, _plan_id(company)).get("locked") or [])
    return frozenset((shut - {one for one, on in own.items() if on}) | {one for one, on in own.items() if not on})


def allows(client, company: Dict[str, Any], feature: str) -> bool:
    """Whether this company has [feature]."""
    return feature not in closed(client, company)


def effective_limit(
    client, company: Dict[str, Any], key: str
) -> Tuple[Optional[int], str]:
    """Return (cap or None if unlimited, plan label). 0 is a cap like any other: none at all.

    While everything is free for everyone there is no plan: the label is empty, and only what
    was said for this one company caps anything."""
    if free_for_all(client):
        label, limits = "", {}
    else:
        plan_id = _plan_id(company)
        entry = _catalog_entry(client, plan_id)
        label, limits = str(entry.get("label") or plan_id), dict(entry.get("limits") or {})
    plan = company.get("plan") if isinstance(company.get("plan"), dict) else {}
    overrides = _limits_from(plan.get("limitOverrides") if plan else None)
    if key in overrides:
        override = overrides[key]
        if override < 0:
            return None, label
        limits[key] = override
    cap = limits.get(key)
    if cap is None or cap < 0:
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


def room_for(client, company_id: str, company: Dict[str, Any], key: str, adding: int = 1) -> Tuple[Optional[Dict[str, Any]], str]:
    """(the counter to write along with it, "") when the plan allows [adding] more of [key], or (None, why not).

    A counter that says too little does not open the door: the documents themselves count.
    """
    limit, label = effective_limit(client, company, key)
    try:
        live = collection_count(client, company_id, key)
    except PlanLimitUnavailableError as exc:
        return None, exc.message
    if limit is not None and max(stored_count(company, key) or 0, live) + adding > limit:
        return None, limit_reached_message(key, limit, label)
    return usage_increment_patch(company, key, live, adding), ""
