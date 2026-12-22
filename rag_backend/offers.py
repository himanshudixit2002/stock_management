"""The next step, offered as a question that "haan" can answer.

A friend who tells you the milk is low says "34 mangwa loon?" in the same
breath. Nova does too, and remembers what she offered, so a bare yes on the next
turn is enough. Accepting an offer never writes anything by itself: it is the
same as having said the words, and ends in the same card.
"""

from __future__ import annotations

import re
from typing import Any, Dict, List, Optional, Tuple

import actions
import hearing
import language
import pending
from facts import InventoryFacts
from pending import is_confirmation

# An offer turned down, or simply ignored, is not repeated for this many offers.
REMEMBERED = 3
_BUSY = {"preview", "bulk_preview", "clarification", "executed", "error", "no_history"}


def make(state: Dict[str, Any], facts: Optional[InventoryFacts], memory: Any) -> Optional[Tuple[str, str]]:
    """(what to ask, what a yes means), or None when there is nothing worth offering."""
    if facts is None or not facts.products or state.get("pending_action") or state.get("executed_actions"):
        return None
    if (state.get("response_kind") or "") in _BUSY or state.get("answered_by") not in {"deterministic", "llm"}:
        return None
    queries = list(getattr(state.get("plan"), "queries", None) or [])
    if len(queries) != 1:
        return None                                   # two answers already; do not add a third thing
    made = _for(queries[0], state, facts, language.is_hinglish(state.get("original_question")))
    if made is None or made[1] in (getattr(memory, "offered", None) or []):
        return None
    return made


def _for(query: Any, state: Dict[str, Any], facts: InventoryFacts, hinglish: bool) -> Optional[Tuple[str, str]]:
    allowed = lambda permission: actions.allowed(permission, state.get("permissions"))  # noqa: E731
    if allowed("canCreatePurchaseOrders"):
        if len(query.products) == 1 and query.kind == "lookup" and not set(query.measures) - {"stock", "cover"}:
            p = query.products[0]
            if p.needs_reorder and p.suggested_reorder_qty > 0:
                n = p.suggested_reorder_qty
                return (f"**{n}** mangwa loon?" if hinglish else f"Shall I order **{n}**?", f"order {n} units of {p.name}")
        elif set(query.statuses) & {"low", "out", "reorder"} and not (query.scopes or query.excluded or query.ranges):
            rows: List[Any] = facts.needs_reorder
            if len(rows) > 1:
                if "mangwaiye" in (state.get("generation") or ""):
                    return ("Order bana doon?", "order what each low stock item needs")
                return (
                    f"Kul **{len(rows)}** cheezein mangwani hain, order bana doon?"
                    if hinglish
                    else f"**{len(rows)}** need restocking, shall I order them?",
                    "order what each low stock item needs",
                )
            if rows and rows[0].suggested_reorder_qty > 0:
                n, p = rows[0].suggested_reorder_qty, rows[0]
                return (f"**{n}** mangwa loon?" if hinglish else f"Shall I order **{n}**?", f"order {n} units of {p.name}")
    if query.kind == "receivables" and state.get("client_actions") and allowed("canViewInvoices"):
        named = (query.scopes.get("customer") or [None])[0]
        late = facts.overdue_parties()
        who = named or (late[0].customer_name if late else None)
        if who and any(p.customer_name == who for p in late):
            return (
                "Reminder bhej doon?" if hinglish else "Shall I send a reminder?", f"remind {who} to pay",
            )
    return None


_SAID_AGAIN = (
    (re.compile(r"^order\b"), re.compile(r"(?:re ?)?order|mangwa\w*|manga\w*|bana\w*|bhej\w*")),
    (re.compile(r"^remind\b"), re.compile(r"remind\w*|yaad|dila\w*|bhej\w*|message|send")),
)


# "Order them", "sab mangwa lo".
_WITH_VERB = pending._YES | pending._WITH_YES | {"lo", "lena", "them", "these", "those", "all", "sab", "sabhi", "inko", "ye", "yeh", "woh"}


def accepted(text: str, offer: str) -> bool:
    """Whether [text] takes up [offer]: "haan", or the offer's own verb back.

    "Haan mangwa do" and "mangwa do" both say yes to "34 mangwa loon?". A number,
    a product or a no makes it something else, to be read as it stands.
    """
    if not offer:
        return False
    if is_confirmation(text):
        return True
    said = [w for w in hearing.plain(text).split()]
    verb = next((again for kind, again in _SAID_AGAIN if kind.search(offer)), None)
    if verb is None or not said or len(said) > 7 or any(w.isdigit() for w in said):
        return False
    return any(verb.fullmatch(w) for w in said) and all(
        verb.fullmatch(w) or w in _WITH_VERB for w in said
    )


def add_to(text: str, ask: str) -> str:
    """[text] with the offer at the end of its spoken opening."""
    parts = text.split("\n\n")
    for i, part in enumerate(parts):
        if part.strip() and not part.startswith(("#", "|", ">")):
            parts[i] = f"{part.rstrip()} {ask}"
            return "\n\n".join(parts)
    return f"{ask}\n\n{text}" if text else ask
