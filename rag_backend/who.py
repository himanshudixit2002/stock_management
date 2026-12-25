"""Who is asking, and what the shop lets them see and do. The same rules as the app's.

Held for one request, like the currency in ``money.py``: an offer or a figure is made many
calls deep, and every place that had to be told who asks was a place that could forget it.
"""

from __future__ import annotations

from contextvars import ContextVar
from typing import Any, Dict, FrozenSet, Tuple

_allowed: ContextVar[FrozenSet[str]] = ContextVar("allowed", default=frozenset({"*"}))

# One of each is enough.
BILLS = ("canViewInvoices",)
COSTS = ("canViewCosts",)                            # UserModel.seesCosts in the app
# What the shop earned is on the Reports page, for whoever may see what goods cost.
PROFIT = ("seesProfit",)
EXPENSES = ("canViewExpenses", "canManageExpenses")
ORDER = ("canCreatePurchaseOrders",)

# What a question about something needs.
_ASKING: Dict[str, Tuple[Tuple[str, ...], ...]] = {
    **dict.fromkeys(("sales", "best_sellers", "slow_sellers", "bills", "buyers", "owed", "i_owe", "paid_in"), (BILLS,)),
    **dict.fromkeys(("cost", "profit_each", "loss", "low_profit", "high_profit"), (COSTS,)),
    "earned": (BILLS, COSTS, ("canViewReports",)), "spent": (EXPENSES,),
}


def sees_costs(role: Any, own: Any) -> bool:
    """Whether somebody with the rights of [role], and with what was set for them alone
    ([own]), sees what goods cost. As ``AppPermissions.costsIn`` and ``withSpecial``.

    Rights saved before this one existed do not name it. Then it is as it was: whoever may
    edit products or see the reports sees them."""

    def said(rights: Any) -> bool:
        rights = rights if isinstance(rights, dict) else {}
        named = rights.get("canViewCosts")
        return named if isinstance(named, bool) else rights.get("canEditProducts") is True or rights.get("canViewReports") is True

    named = own.get("canViewCosts") if isinstance(own, dict) else None
    return named if isinstance(named, bool) else said(role) or said(own)


def use(permissions: Any) -> None:
    """Answer somebody with [permissions] for the rest of this request."""
    have = frozenset(permissions or ())
    _allowed.set(have | {"seesProfit"} if {"canViewCosts", "canViewReports"} <= have else have)


def may(*wanted: str) -> bool:
    """Whether one of [wanted] is allowed."""
    have = _allowed.get()
    return "*" in have or any(w in have for w in wanted)


def missing(about: str) -> str:
    """The permission somebody lacks to ask about [about], or ""."""
    return next((needed[0] for needed in _ASKING.get(about, ()) if not may(*needed)), "")
