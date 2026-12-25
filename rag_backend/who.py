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
PROFIT = ("canViewReports",)
COSTS = ("canViewReports", "canEditProducts")        # product_page_view.dart, "You buy at"
EXPENSES = ("canViewExpenses", "canManageExpenses")
ORDER = ("canCreatePurchaseOrders",)

# What a question about something needs.
_ASKING: Dict[str, Tuple[Tuple[str, ...], ...]] = {
    **dict.fromkeys(("sales", "best_sellers", "slow_sellers", "bills", "buyers", "owed", "i_owe", "paid_in"), (BILLS,)),
    **dict.fromkeys(("cost", "profit_each", "loss", "low_profit", "high_profit"), (COSTS,)),
    "earned": (BILLS, PROFIT), "spent": (EXPENSES,),
}


def use(permissions: Any) -> None:
    """Answer somebody with [permissions] for the rest of this request."""
    _allowed.set(frozenset(permissions or ()))


def may(*wanted: str) -> bool:
    """Whether one of [wanted] is allowed."""
    have = _allowed.get()
    return "*" in have or any(w in have for w in wanted)


def missing(about: str) -> str:
    """The permission somebody lacks to ask about [about], or ""."""
    return next((needed[0] for needed in _ASKING.get(about, ()) if not may(*needed)), "")
