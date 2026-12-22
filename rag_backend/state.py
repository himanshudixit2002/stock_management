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
    confirm_action_id: Optional[str]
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
    # Real execution steps collected during this turn (never invented prose).
    trace_steps: List[Dict[str, Any]]

    # --- telemetry ---
    answered_by: str     # deterministic | llm | pending | fallback
    llm_calls: int
