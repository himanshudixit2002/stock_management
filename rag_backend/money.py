"""Amounts in the shop's own currency.

The symbol is a workspace setting, and the app shows it on every screen. Answers
used to give bare figures, so the same sale read "3,292.20" in a sentence and
"₹3,292" on the card below it.

It is held per request rather than passed down, because an amount is formatted
some forty calls deep and none of the callers in between care.
"""

from __future__ import annotations

import re
from contextvars import ContextVar

# What the app falls back to when billing settings have not been filled in.
DEFAULT_SYMBOL = "₹"

# The other ways a rupee gets typed into the setting. Same list as the app's
# lib/utils/currency.dart.
_RUPEE_SPELLINGS = {"RS", "INR", "रु", "रू"}

# Every place a comma goes in 1,23,45,678.90.
_LAKHS = re.compile(r"(?<=\d)(?=(?:\d\d)*\d{3}\.)")

_symbol: ContextVar[str] = ContextVar("currency_symbol", default="")


def use(symbol: str) -> None:
    """Format amounts with [symbol] for the rest of this request."""
    _symbol.set((symbol or "").strip())


def symbol() -> str:
    return _symbol.get()


def _is_rupee(shown: str) -> bool:
    return not shown or DEFAULT_SYMBOL in shown or shown.upper().replace(".", "") in _RUPEE_SPELLINGS


def grouped(value: int) -> str:
    """A count with its commas: 1,20,000 where rupees are used, 120,000 elsewhere."""
    size = abs(int(value))
    figure = _LAKHS.sub(",", f"{size}.00")[:-3] if _is_rupee(_symbol.get()) else f"{size:,}"
    return f"{'-' if value < 0 else ''}{figure}"


def rupees(value: float) -> str:
    """An amount as people say it: no paise when there are none."""
    text = money(value)
    return text[:-3] if text.endswith(".00") else text


def money(value: float) -> str:
    """₹3,28,381.20 for rupees, $328,381.20 for anything else, as on the app's cards."""
    shown = _symbol.get()
    size = abs(value)
    figure = _LAKHS.sub(",", f"{size:.2f}") if _is_rupee(shown) else f"{size:,.2f}"
    return f"{'-' if value < 0 else ''}{shown}{figure}"
