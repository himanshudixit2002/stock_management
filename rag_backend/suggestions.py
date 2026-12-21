"""Follow-up chips and proactive nudges, computed from the fact layer.

These never call a model. A chip is a precise next question the deterministic
bank already knows how to answer, so tapping one stays on the free path. A
nudge is one grounded sentence about something the current answer did not
already cover — low stock while you were asking about valuation, for example.
"""

from __future__ import annotations

from typing import Any, Dict, List, Optional

import language
from facts import InventoryFacts

MAX_CHIPS = 4

# Turns where the user is mid-decision. Extra chips would compete with
# Confirm / Cancel and with "which product did you mean?".
_QUIET_KINDS = {"preview", "bulk_preview", "clarification"}


def _chip(label: str, prompt: str) -> Dict[str, str]:
    return {"label": label, "prompt": prompt}


def _q(question: str) -> str:
    return " ".join((question or "").lower().split())


def _about(question: str, phrases: tuple) -> bool:
    q = _q(question)
    return any(p in q for p in phrases)


def nudge(
    facts: Optional[InventoryFacts],
    question: str,
    lang: str = "english",
    kind: str = "prose",
) -> Optional[str]:
    """One sentence about something that stands out, or None."""
    if facts is None or kind in _QUIET_KINDS:
        return None
    if not facts.products:
        return None

    s = facts.summary()
    hinglish = lang == "hinglish"

    if s["out_of_stock_count"] and not _about(
        question, ("out of stock", "khatam", "zero", "low stock", "running low", "kam stock")
    ):
        name = facts.out_of_stock[0].name
        n = s["out_of_stock_count"]
        if hinglish:
            return (
                f"> **Dhyan do:** abhi **{n}** products zero pe hain, "
                f"**{name}** bhi unmein hai."
            )
        return (
            f"> **Heads-up:** **{n}** product{'s' if n != 1 else ''} "
            f"{'are' if n != 1 else 'is'} at zero right now, including **{name}**."
        )

    if s["low_stock_count"] and not _about(
        question,
        (
            "low stock", "running low", "below threshold", "reorder",
            "order next", "kam stock", "restock",
        ),
    ):
        n = s["low_stock_count"]
        if hinglish:
            return (
                f"> **Dhyan do:** **{n}** products apne threshold se neeche hain. "
                f"Bolo *low stock dikhao* to main list nikaal doon."
            )
        return (
            f"> **Heads-up:** **{n}** product{'s' if n != 1 else ''} "
            f"{'are' if n != 1 else 'is'} below threshold. "
            f"Ask *what's running low?* and I'll list them."
        )

    return None


def follow_ups(
    question: str,
    facts: Optional[InventoryFacts],
    *,
    kind: str = "prose",
    intent: str = "KNOWLEDGE",
    lang: str = "english",
    executed: bool = False,
) -> List[Dict[str, str]]:
    """Context-aware next questions, as `{label, prompt}` chips."""
    if kind in _QUIET_KINDS:
        return []

    hinglish = lang == "hinglish"
    chips: List[Dict[str, str]] = []

    def add(en_label: str, en_prompt: str, hi_label: str, hi_prompt: str) -> None:
        chips.append(
            _chip(hi_label, hi_prompt) if hinglish else _chip(en_label, en_prompt)
        )

    if executed or kind == "executed":
        add(
            "Show updated stock",
            "Give me a stock snapshot",
            "Updated stock dikhao",
            "stock snapshot do",
        )
        add(
            "Record another movement",
            "What should I reorder, and how much?",
            "Aur kya order karun?",
            "kya order karna hai",
        )
        add(
            "What's running low?",
            "Which products are running low on stock?",
            "Kya low stock hai?",
            "low stock dikhao",
        )
        return chips[:MAX_CHIPS]

    if _about(question, ("low stock", "running low", "out of stock", "kam stock", "khatam", "stock alert")):
        add(
            "What should I reorder?",
            "What should I reorder, and how much?",
            "Kya order karun?",
            "kya order karna hai",
        )
        add(
            "What's expiring soon?",
            "Which products are expiring soon?",
            "Kya expire hone wala hai?",
            "expiry wale items dikhao",
        )
        add(
            "Restock everything low",
            "Restock all low stock items back to their minimum",
            "Low stock restock karo",
            "restock all low stock items back to their minimum",
        )
        add(
            "What runs out first?",
            "Which product will run out first?",
            "Pehle kya khatam hoga?",
            "which product will run out first",
        )
        return chips[:MAX_CHIPS]

    if _about(
        question,
        (
            "reorder", "order next", "what should i buy", "purchase plan",
            "kya order", "order karna",
        ),
    ):
        add(
            "What's running low?",
            "Which products are running low on stock?",
            "Low stock dikhao",
            "low stock dikhao",
        )
        add(
            "What sells fastest?",
            "Which products are my best sellers?",
            "Sabse tez kya bik raha hai?",
            "best sellers dikhao",
        )
        add(
            "What's sitting unsold?",
            "Which products are not selling?",
            "Kya nahi bik raha?",
            "dead stock dikhao",
        )
        return chips[:MAX_CHIPS]

    if _about(
        question,
        (
            "best seller", "top seller", "sells fastest", "valuation",
            "inventory value", "profit", "sales", "grow", "bikri", "munafa",
        ),
    ):
        add(
            "Top movers",
            "Which products are my best sellers?",
            "Top movers dikhao",
            "best sellers dikhao",
        )
        add(
            "Slow movers",
            "Which products are not selling?",
            "Slow movers dikhao",
            "dead stock dikhao",
        )
        add(
            "What should I order next?",
            "What should I order next?",
            "Agla order kya ho?",
            "kya order karna hai",
        )
        return chips[:MAX_CHIPS]

    if _about(question, ("expir", "expiry")):
        add(
            "What's running low?",
            "Which products are running low on stock?",
            "Low stock dikhao",
            "low stock dikhao",
        )
        add(
            "What runs out first?",
            "Which product will run out first?",
            "Pehle kya khatam hoga?",
            "which product will run out first",
        )
        add(
            "Stock snapshot",
            "Give me a stock snapshot",
            "Stock snapshot do",
            "stock snapshot do",
        )
        return chips[:MAX_CHIPS]

    if _about(question, ("snapshot", "summary", "overview", "dashboard", "audit")):
        add(
            "What's running low?",
            "Which products are running low on stock?",
            "Low stock dikhao",
            "low stock dikhao",
        )
        add(
            "What should I reorder?",
            "What should I reorder, and how much?",
            "Kya order karun?",
            "kya order karna hai",
        )
        add(
            "How is my inventory set up?",
            "How is my inventory configured?",
            "Setup kaisa hai?",
            "how is my inventory configured?",
        )
        return chips[:MAX_CHIPS]

    # Default: the three questions a shopkeeper actually opens with.
    add(
        "What's running low?",
        "Which products are running low on stock?",
        "Low stock dikhao",
        "low stock dikhao",
    )
    add(
        "What should I reorder?",
        "What should I reorder, and how much?",
        "Kya order karun?",
        "kya order karna hai",
    )
    add(
        "Stock snapshot",
        "Give me a stock snapshot",
        "Stock snapshot do",
        "stock snapshot do",
    )
    if facts is not None and facts.summary().get("reorder_count"):
        add(
            "What runs out first?",
            "Which product will run out first?",
            "Pehle kya khatam hoga?",
            "which product will run out first",
        )
    return chips[:MAX_CHIPS]


def decorate_turn(
    state: Dict[str, Any],
    facts: Optional[InventoryFacts],
    question: str,
) -> Dict[str, Any]:
    """Attach suggestions, and a nudge when the answer did not already say it."""
    lang = language.detect(question)
    kind = state.get("response_kind") or "prose"
    executed = bool(state.get("executed_actions"))
    intent = state.get("intent") or "KNOWLEDGE"

    note = nudge(facts, question, lang=lang, kind=kind)
    generation = state.get("generation") or ""
    if note and note not in generation:
        # Don't pile a low-stock heads-up onto an answer that already named it.
        already = any(
            marker in generation.lower()
            for marker in (
                "below their threshold",
                "running low",
                "out of stock",
                "at zero",
                "heads-up",
                "dhyan do",
            )
        )
        if not already:
            state["generation"] = generation.rstrip() + "\n\n" + note
            state["nudge"] = note
        else:
            state["nudge"] = None
    else:
        state["nudge"] = note if note and note in generation else None

    state["suggestions"] = follow_ups(
        question,
        facts,
        kind=kind,
        intent=intent,
        lang=lang,
        executed=executed,
    )
    state["language"] = lang
    return state
