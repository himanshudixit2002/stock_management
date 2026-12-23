"""Amounts in the shop's own currency.

The symbol is a workspace setting, and the app shows it on every screen. Answers
used to give bare figures, so the same sale read "3,292.20" in a sentence and
"₹3,292" on the card below it.

It is held per request rather than passed down, because an amount is formatted
some forty calls deep and none of the callers in between care.
"""

from __future__ import annotations

from contextvars import ContextVar

# What the app falls back to when billing settings have not been filled in.
DEFAULT_SYMBOL = "₹"

_symbol: ContextVar[str] = ContextVar("currency_symbol", default="")


def use(symbol: str) -> None:
    """Format amounts with [symbol] for the rest of this request."""
    _symbol.set((symbol or "").strip())


def symbol() -> str:
    return _symbol.get()


def money(value: float) -> str:
    sign = "-" if value < 0 else ""
    return f"{sign}{_symbol.get()}{abs(value):,.2f}"
