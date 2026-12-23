from typing import Any, Dict, List, Optional, Set, TypedDict


class GraphState(TypedDict, total=False):
    """State threaded through the inventory agent graph."""

    # --- request ---
    question: str
    history: Optional[List[Dict[str, str]]]
    provided_context: Optional[str]
    company_id: str
    business_type: str
    session_id: str
    original_question: str
    # The recogniser's other guesses at the same words, best first.
    alternatives: List[str]
    heard: Any                    # hearing.Heard: the sentence, understood
    # What the message was taken to mean, when that took some working out.
    understood: Optional[Dict[str, str]]      # {meaning, say, by}
    settled: Optional[Dict[str, Any]]         # {answer, kind, by}: answered already
    # The nearest meanings, for when nothing else understands: {options, bare}.
    guesses: Optional[Dict[str, Any]]
    choosing: Optional[bool]                  # "did you mean" is what was answered
    change: Any                   # stock_talk.Change being put together
    user_name: Optional[str]
    speech: Optional[Dict[str, str]]      # {text, lang}: the answer as it is said
    expects_reply: bool
    declined: bool                # said no to the last offer
    offer: Optional[str]          # what a bare yes to this answer would mean
    confirm_action_id: Optional[str]
    # The app can carry out actions itself (actions.py). Older ones cannot, and
    # are never sent a card they have no way to run.
    client_actions: bool
    action: Any                   # actions.Draft for this turn
    # Buttons offered with the answer: [{label, icon, prompt | open}].
    actions: Optional[List[Dict[str, Any]]]
    pronoun_status: str
    pronoun_options: Optional[List[Dict[str, Any]]]
    memory: Any
    focus_product: Any

    # The permission keys the caller holds ('*' for admin/owner), or None when
    # they could not be established. Every write the agent performs goes through
    # the Admin SDK, which bypasses firestore.rules, so this is what stops the
    # assistant doing on someone's behalf what the app itself would refuse them.
    permissions: Optional[Set[str]]

    # --- routing ---
    intent: str          # EXECUTION | ANALYTICS | KNOWLEDGE
    route_source: str    # regex | llm | pending | cache
    retries: int

    # --- facts (the single source of truth for this turn) ---
    facts: Any                    # InventoryFacts
    context_block: str            # rendered prompt context
    focus: List[Any]              # ProductFacts the question is about
    plan: Any                     # planner.Plan: the question as operations

    # --- output ---
    generation: str
    executed_actions: List[Dict[str, Any]]
    analytics_data: Optional[Dict[str, Any]]
    structured_payload: Optional[Dict[str, Any]]

    # The rows behind a list answer (low stock, reorder plan, bulk targets), so
    # the client renders cards with actions instead of re-parsing markdown.
    items: Optional[List[Dict[str, Any]]]

    # --- how the client should render this answer ---
    # preview | bulk_preview | clarification | product_detail | report |
    # no_history | executed | prose
    response_kind: str

    # --- confirmation flow ---
    pending_action: Optional[Dict[str, Any]]
    clarification_options: Optional[List[Dict[str, Any]]]

    # Follow-up chips for the client: [{label, prompt}, ...]. Additive.
    suggestions: Optional[List[Dict[str, Any]]]
    # One grounded heads-up sentence, also appended to the answer when useful.
    nudge: Optional[str]
    language: str

    # Structured visualization attached when the answer benefits from a chart,
    # KPI grid, or single-product spotlight card.
    visual: Optional[Dict[str, Any]]
    # A message with several questions, answered one by one: [{title, text,
    # visual, items}]. `generation` holds the same content as one document.
    sections: Optional[List[Dict[str, Any]]]
    # What the answer rests on: {as_of, records: [{kind, count}]}.
    evidence: Optional[Dict[str, Any]]
    # Solved over the shop graph, so it already answers exactly what was asked.
    reasoned: bool
    # Real execution steps collected during this turn (never invented prose).
    trace_steps: List[Dict[str, Any]]

    # --- telemetry ---
    answered_by: str     # deterministic | llm | pending | fallback
    llm_calls: int
