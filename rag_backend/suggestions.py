"""Follow-up chips and proactive nudges, computed from the fact layer.

These never call a model. A chip is a precise next question the deterministic
bank already knows how to answer, so tapping one stays on the free path. A
nudge is one grounded sentence about something the current answer did not
already cover — low stock while you were asking about valuation, for example.

Anti-spam rules:
* at most one nudge per read / analytics / greeting turn;
* never the same nudge kind twice in recent turns (`SessionMemory.nudges_shown`);
* never on writes, confirms, cancels, or errors.
"""

from __future__ import annotations

from typing import Any, Dict, List, Optional, Tuple

import language
from facts import InventoryFacts
from pending import is_cancellation, is_confirmation

MAX_CHIPS = 4

# Turns where the user is mid-decision. Extra chips would compete with
# Confirm / Cancel and with "which product did you mean?".
_QUIET_KINDS = {"preview", "bulk_preview", "clarification"}
_NO_NUDGE_KINDS = _QUIET_KINDS | {"executed", "error"}


def _chip(label: str, prompt: str) -> Dict[str, str]:
    return {"label": label, "prompt": prompt}


def _q(question: str) -> str:
    return " ".join((question or "").lower().split())


def _about(question: str, phrases: tuple) -> bool:
    q = _q(question)
    return any(p in q for p in phrases)


def _nudge_blocked(question: str, kind: str, state: Optional[Dict[str, Any]] = None) -> bool:
    if kind in _NO_NUDGE_KINDS:
        return True
    if is_confirmation(question) or is_cancellation(question):
        return True
    if state:
        if state.get("intent") == "KNOWLEDGE":
            # "Thanks" and "hello" are talk. Tacking a stock warning onto them
            # makes every reply longer than the thing it replies to.
            return True
        if state.get("offer"):
            return True                           # one thing to respond to is enough
        if state.get("executed_actions"):
            return True
        if state.get("pending_action"):
            return True
        if state.get("reasoned"):
            # A precise question got a precise answer; an unrelated heads-up
            # under it reads as not having listened.
            return True
        if (state.get("answered_by") or "") == "fallback":
            return True
        if (state.get("response_kind") or "") in _NO_NUDGE_KINDS:
            return True
    return False


def pick_nudge(
    facts: Optional[InventoryFacts],
    question: str,
    lang: str = "english",
    kind: str = "prose",
    memory: Any = None,
    state: Optional[Dict[str, Any]] = None,
) -> Tuple[Optional[str], Optional[str]]:
    """Return ``(kind, sentence)`` for at most one grounded nudge."""
    if facts is None or _nudge_blocked(question, kind, state):
        return None, None
    if not facts.products:
        return None, None

    s = facts.summary()
    hinglish = lang == "hinglish"
    recent = getattr(memory, "nudges_shown", None) or []

    def blocked(nudge_kind: str) -> bool:
        return nudge_kind in recent[-2:]

    candidates: List[Tuple[str, str]] = []

    if s["out_of_stock_count"] and not _about(
        question, ("out of stock", "khatam", "zero", "low stock", "running low", "kam stock")
    ):
        name = facts.out_of_stock[0].name
        n = s["out_of_stock_count"]
        if hinglish:
            text = (
                f"> **Dhyan do:** **{name}** khatam hai"
                + (f", aur {n - 1} aur bhi." if n > 1 else ".")
            )
        else:
            text = (
                f"> **Heads-up:** **{name}** is out of stock"
                + (f", and {n - 1} more." if n > 1 else ".")
            )
        candidates.append(("out_of_stock", text))

    if s["low_stock_count"] and not _about(
        question,
        (
            "low stock", "running low", "below threshold", "reorder",
            "order next", "kam stock", "restock",
        ),
    ):
        n = s["low_stock_count"]
        if hinglish:
            text = (
                f"> **Dhyan do:** **{n}** products apne threshold se neeche hain."
            )
        else:
            text = (
                f"> **Heads-up:** **{n}** product{'s' if n != 1 else ''} "
                f"{'are' if n != 1 else 'is'} below threshold."
            )
        candidates.append(("low_stock", text))

    expiring = facts.expiring_soon() if hasattr(facts, "expiring_soon") else []
    if expiring and not _about(question, ("expir", "expiry", "expire")):
        n = len(expiring)
        first = expiring[0]
        label = first.product_name or first.batch_number
        if hinglish:
            text = (
                f"> **Dhyan do:** **{n}** batches **30** din mein expire honge, "
                f"**{label}** bhi unmein hai."
            )
        else:
            text = (
                f"> **Heads-up:** **{n}** batch{'es' if n != 1 else ''} "
                f"expire within 30 days, including **{label}**."
            )
        candidates.append(("expiry", text))

    anomalies = getattr(facts, "margin_anomalies", []) or []
    if anomalies and not _about(question, ("margin", "cost price", "munafa")):
        n = len(anomalies)
        name = anomalies[0].name
        if hinglish:
            text = (
                f"> **Dhyan do:** **{n}** products ki price check karo, jaise **{name}**."
            )
        else:
            text = (
                f"> **Heads-up:** **{n}** product{'s' if n != 1 else ''} "
                f"{'need' if n != 1 else 'needs'} a price check, including **{name}**."
            )
        candidates.append(("margin", text))

    for nudge_kind, text in candidates:
        if not blocked(nudge_kind):
            return nudge_kind, text
    return None, None


def nudge(
    facts: Optional[InventoryFacts],
    question: str,
    lang: str = "english",
    kind: str = "prose",
    memory: Any = None,
    state: Optional[Dict[str, Any]] = None,
) -> Optional[str]:
    """One sentence about something that stands out, or None."""
    _, text = pick_nudge(facts, question, lang=lang, kind=kind, memory=memory, state=state)
    return text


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

    if _about(
        question,
        (
            "overdue", "payment due", "paisa baki", "paisa baaki",
            "receivable", "collections", "udhaar", "udhar",
        ),
    ):
        add(
            "What's running low?",
            "Which products are running low on stock?",
            "Low stock dikhao",
            "low stock dikhao",
        )
        add(
            "What's expiring soon?",
            "What stock is expiring in the next 30 days?",
            "Kya expire hone wala hai?",
            "Agle 30 din mein kaunsa stock expire ho raha hai?",
        )
        add(
            "Dead stock",
            "What stock hasn't sold in 60 days?",
            "Dead stock dikhao",
            "Kaunsa stock 60 din se nahi bika?",
        )
        return chips[:MAX_CHIPS]

    if _about(question, ("low-margin", "low margin", "margin killer", "kam margin")):
        add(
            "Dead stock",
            "What stock hasn't sold in 60 days?",
            "Dead stock dikhao",
            "dead stock dikhao",
        )
        add(
            "What's running low?",
            "Which products are running low on stock?",
            "Low stock dikhao",
            "low stock dikhao",
        )
        add(
            "Stock snapshot",
            "Give me a stock snapshot",
            "Stock snapshot do",
            "stock snapshot do",
        )
        return chips[:MAX_CHIPS]

    if _about(question, ("dead stock", "hasn't sold", "nahi bika", "not selling")):
        add(
            "Low-margin items",
            "Show low-margin items",
            "Low-margin items batao",
            "Low-margin items batao",
        )
        add(
            "What's running low?",
            "Which products are running low on stock?",
            "Low stock dikhao",
            "low stock dikhao",
        )
        add(
            "Overdue collections",
            "Which customers have overdue payments today?",
            "Payment due dikhao",
            "Aaj kis customer ka payment due hai?",
        )
        return chips[:MAX_CHIPS]

    if _about(question, ("expir", "expiry", "expire")):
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
    memory: Any = None,
) -> Dict[str, Any]:
    """Attach suggestions, and a nudge when the answer did not already say it."""
    lang = language.detect(question)
    kind = state.get("response_kind") or "prose"
    executed = bool(state.get("executed_actions"))
    intent = state.get("intent") or "KNOWLEDGE"

    nudge_kind, note = pick_nudge(
        facts, question, lang=lang, kind=kind, memory=memory, state=state
    )
    generation = state.get("generation") or ""
    if note and note not in generation:
        already = any(
            marker in generation.lower()
            for marker in (
                "below their threshold",
                "running low",
                "out of stock",
                "at zero",
                "heads-up",
                "dhyan do",
                "expire within",
                "margin i can't",
            )
        )
        if not already:
            state["generation"] = generation.rstrip() + "\n\n" + note
            state["nudge"] = note
            state["nudge_kind"] = nudge_kind
        else:
            state["nudge"] = None
            state["nudge_kind"] = None
    else:
        shown = note if note and note in generation else None
        state["nudge"] = shown
        state["nudge_kind"] = nudge_kind if shown else None

    general = follow_ups(
        question,
        facts,
        kind=kind,
        intent=intent,
        lang=lang,
        executed=executed,
    )
    # Next questions about the same category or supplier come first.
    chips = list(state.get("suggestions") or [])
    prompts = {c["prompt"].lower() for c in chips}
    chips += [c for c in general if c["prompt"].lower() not in prompts]
    state["suggestions"] = chips[:MAX_CHIPS]
    state["language"] = lang
    return state
