"""
Agent nodes.

The rewrite fixes the structural problems that made the assistant unreliable:

* `retrieve_node` used to branch on an intent literal (`"ACTION"`) the router
  never emitted, so the execution agent fell through to the knowledge branch and
  received a one-line summary. It had to *guess* barcodes. That is fixed — it
  now gets resolved product facts for exactly the SKUs the question is about.
* The analytics node built a full-catalog context block and then never read it.
  It now consumes the fact layer directly.
* Tool results were `str(dict)` — the model was reading Python repr. They are
  compact JSON now.
* Mutations preview first and execute from server-side structured state, instead
  of regex-scraping a previously rendered markdown table.
"""

from __future__ import annotations

import asyncio
import json
import re
import time
from typing import Any, Dict, List, Optional, Tuple

from langchain_core.callbacks.manager import adispatch_custom_event
from langchain_core.messages import AIMessage, HumanMessage, SystemMessage, ToolMessage
from pydantic import BaseModel, Field

import actions
import bulk
import conversation
import deterministic
import hearing
import language
import llm as llm_factory
import money
import persona
import planner
import reasoner
import stock_talk
import units
import verify
import writes
from facts import InventoryFacts, ProductFact, fact_store
from guardrails import InventoryGuardrails
from knowledge_graph import graph_for
from pending import (
    attach_stock_preview,
    is_cancellation,
    is_confirmation,
    is_preview_edit,
    pending_actions,
    preview_edit_quantity,
)
from resolver import ProductResolver, resolver_for
from state import GraphState

MAX_HISTORY_TURNS = 6
MAX_HISTORY_CHARS = 600
MAX_TOOL_ITERATIONS = 4
MAX_CONTEXT_PRODUCTS = 12


# ---------------------------------------------------------------------------
# Tool schemas
# ---------------------------------------------------------------------------

class search_products(BaseModel):
    """Find products by name, partial name, or barcode. Use this before any action
    when you are not certain which product the user means."""

    query: str = Field(description="Product name, partial name, or barcode.")
    limit: int = Field(default=5, description="Maximum matches to return.")


class get_product(BaseModel):
    """Get full live detail for one product: stock, availability, burn rate,
    days of cover, reorder point, price."""

    product: str = Field(description="Exact product name or barcode.")


class list_products(BaseModel):
    """List products in a named category of interest."""

    filter: str = Field(
        description=(
            "One of: low_stock, out_of_stock, dead_stock, untracked, "
            "needs_reorder, overstocked, top_sellers, all"
        )
    )
    limit: int = Field(default=15, description="Maximum rows to return.")


class inventory_summary(BaseModel):
    """Aggregate counts and valuation across the whole catalog."""


class query_inventory(BaseModel):
    """Compute an exact answer over the whole catalog: filter, group, total,
    average, count or rank. Use this for every figure you are about to state that
    is not already given to you. Never add up, average or compare numbers yourself."""

    category: str = Field(default="", description="Only this category.")
    supplier: str = Field(default="", description="Only products from this supplier.")
    location: str = Field(default="", description="Only this shelf or location; stock is counted there.")
    name_contains: str = Field(default="", description="Only products whose name contains these words.")
    status: List[str] = Field(
        default_factory=list,
        description=(
            "Keep products meeting all of: low, out, in_stock, reorder, dead, "
            "overstocked, expiring, expired, low_margin, loss."
        ),
    )
    within_days: int = Field(default=0, description="Window for expiring or dead. 0 uses the default.")
    range_field: str = Field(
        default="", description="Field for min/max: price, cost, margin, stock, value, sold, cover."
    )
    min: Optional[float] = Field(default=None, description="Lowest allowed value of range_field.")
    max: Optional[float] = Field(default=None, description="Highest allowed value of range_field.")
    measure: str = Field(
        default="",
        description="What to compute: stock, value, cost_value, price, cost, margin, sold, cover.",
    )
    calculate: str = Field(default="", description="total, average or count. Leave empty to list.")
    group_by: str = Field(default="", description="category, supplier or location.")
    order: str = Field(default="", description="highest or lowest, by the measure.")
    limit: int = Field(default=10, description="Maximum rows.")


class simulate_financial_impact(BaseModel):
    """Model the cash and margin effect of buying or selling a quantity."""

    product: str = Field(description="Exact product name or barcode.")
    action_type: str = Field(description="One of: reorder, sell, clearance.")
    qty: int = Field(description="Number of units involved.")


class update_stock(BaseModel):
    """Change an existing product's stock level. Positive adds, negative deducts."""

    product: str = Field(description="Exact product name or barcode.")
    qty_change: int = Field(description="Units to add (positive) or deduct (negative).")
    reason: str = Field(default="AI adjustment", description="Why the stock changed.")
    location: str = Field(
        default="",
        description="Which location the stock moves at. Required when the product holds stock in more than one.",
    )
    unit: str = Field(
        default="",
        description="The unit the user counted in when it is the product's pack, e.g. 'box' for 'add 2 boxes' (then qty_change is 2). Leave empty for single units.",
    )


class create_purchase_order(BaseModel):
    """Draft a purchase order to a supplier."""

    product: str = Field(description="Exact product name or barcode.")
    reorder_qty: int = Field(description="Units to order.")
    supplier_name: str = Field(default="", description="Supplier, if specified.")
    unit: str = Field(
        default="",
        description="The unit the user ordered in when it is the product's pack, e.g. 'box' for 'order 5 boxes' (then reorder_qty is 5). Leave empty for single units.",
    )


class transfer_stock(BaseModel):
    """Move stock between two locations."""

    product: str = Field(description="Exact product name or barcode.")
    from_location: str = Field(description="Source location.")
    to_location: str = Field(description="Destination location.")
    qty: int = Field(description="Units to move.")


class audit_inventory(BaseModel):
    """Set stock to a physically counted quantity."""

    product: str = Field(description="Exact product name or barcode.")
    actual_stock: int = Field(description="Counted quantity.")
    notes: str = Field(default="Physical audit", description="Audit notes.")


class create_product(BaseModel):
    """Add a brand new product to the catalog.

    Only call this when the product genuinely does not exist yet — search first.
    Leave a field out rather than guessing it: a wrong price or shelf looks
    authoritative and quietly corrupts stock valuation and reporting.
    """

    name: str = Field(description="Full product name, as it should appear in the catalog.")
    quantity: int = Field(description="Opening stock quantity.")
    location: str = Field(default="", description="Where the stock sits. Must be one of the company's locations.")
    barcode: str = Field(default="", description="Barcode, if the user gave one.")
    category_name: str = Field(default="", description="Category name. Must be one the company already uses.")
    cost_price: float = Field(default=0.0, description="Purchase cost per unit.")
    selling_price: float = Field(default=0.0, description="Sale price per unit.")
    low_stock_threshold: int = Field(default=10, description="Reorder alert level.")
    unit: str = Field(default="pcs", description="Unit of measure, e.g. pcs, box, Tube.")
    brand: str = Field(default="", description="Manufacturer or brand.")
    size: str = Field(default="", description="Pack size, e.g. 30gm, Pack of 5.")
    vendor_name: str = Field(default="", description="Supplier, if given.")


class set_reorder_threshold(BaseModel):
    """Change a product's low-stock safety threshold."""

    product: str = Field(description="Exact product name or barcode.")
    new_threshold: int = Field(description="New minimum threshold.")


class bulk_action(BaseModel):
    """Apply one change to EVERY product in a named group.

    Use this — never the single-product tools, and never create_product — when
    the request is about a *set* of products rather than one: "all low stock
    items", "everything out of stock", "every product in Dairy". The group is
    resolved from live data, and the user confirms the full list before
    anything is written.
    """

    operation: str = Field(
        description=(
            "add_stock (add `qty` to each), deduct_stock (remove `qty` from each), "
            "top_up_to_min (raise each to its own threshold), "
            "create_purchase_order (draft a PO per product), "
            "set_threshold (set each product's reorder threshold to `qty`), "
            "audit (record a counted stock of `qty` on each)."
        )
    )
    selector: str = Field(
        description=(
            "Which products: low_stock, out_of_stock, needs_reorder, dead_stock, "
            "overstocked, untracked, all, category:<name>, or location:<name>. "
            "Use a category or location name the company actually has."
        )
    )
    qty: int = Field(
        default=0,
        description=(
            "Units per product. Leave 0 for top_up_to_min, and for "
            "create_purchase_order when each product should be ordered at its "
            "own suggested quantity."
        ),
    )


class do_in_app(BaseModel):
    """Prepare something the app does for the user: record a payment, add an
    expense, customer, supplier or category, change prices, set credit, set a
    product's supplier or category, report damage, remind a customer, start a
    bill. Repeat what the user said; never fill in a detail they did not give."""

    action: str = Field(description="One of: " + ", ".join(sorted(actions.BY_NAME)) + ".")
    said: str = Field(description="The request in plain English, with every name and number the user gave.")


READ_TOOLS = [
    search_products,
    get_product,
    list_products,
    inventory_summary,
    query_inventory,
    simulate_financial_impact,
]
WRITE_TOOLS = [
    create_product,
    update_stock,
    create_purchase_order,
    transfer_stock,
    audit_inventory,
    set_reorder_threshold,
    bulk_action,
]
EXECUTION_TOOLS = READ_TOOLS + WRITE_TOOLS

WRITE_TOOL_NAMES = {t.__name__ for t in WRITE_TOOLS}

# The `AppPermissions` key each write tool corresponds to, using the same
# strings the Flutter client uses. Everything here writes through the Firebase
# Admin SDK, which bypasses firestore.rules entirely — so without this map a
# viewer who is denied `canStockIn` in the app could simply ask the assistant to
# add stock instead, and it would succeed.
WRITE_TOOL_PERMISSIONS = {
    "create_product": "canAddProducts",
    "update_stock": "canAdjustStock",
    "create_purchase_order": "canCreatePurchaseOrders",
    "transfer_stock": "canTransfer",
    "audit_inventory": "canAdjustStock",
    "set_reorder_threshold": "canEditProducts",
    # `bulk_action` is a dispatcher, not a write of its own: a bulk request is
    # executed as its inner tool, and that inner tool is what the choke point
    # actually checks. It is mapped anyway for two reasons. It keeps the
    # "every write tool has a permission" invariant total, with no exception to
    # remember. And it means that if a malformed plan ever arrives without its
    # `inner_tool`, the fallback lands on a real grant instead of on the empty
    # string, which `may_run_tool` would have read as "needs nothing".
    "bulk_action": "canAdjustStock",
}

# The wrapper a bulk action travels as. Not a tool anyone may run.
BULK_SENTINEL = "__bulk__"

# What each bulk operation maps to, so one grant check covers both routes: a
# bulk stock change is still a stock change, and must not become a way around
# `canAdjustStock`.
BULK_OPERATIONS = {
    "add_stock": ("update_stock", "fixed"),
    "deduct_stock": ("update_stock", "fixed"),
    "top_up_to_min": ("update_stock", "to_min"),
    "restock_to_min": ("update_stock", "to_min"),
    "create_purchase_order": ("create_purchase_order", "suggested"),
    "purchase_order": ("create_purchase_order", "suggested"),
    "reorder": ("create_purchase_order", "suggested"),
    "set_threshold": ("set_reorder_threshold", "fixed"),
    "audit": ("audit_inventory", "fixed"),
}


def permission_for_tool(tool: str) -> str:
    """The permission [tool] needs, or '' when it only reads."""
    return WRITE_TOOL_PERMISSIONS.get(tool, "")


def may_run_tool(tool: str, permissions) -> bool:
    """Whether a caller holding [permissions] may run [tool].

    [permissions] is the set of granted keys, or None when the caller's grants
    could not be established — in which case reads are still fine but writes are
    refused, so a Firestore hiccup denies rather than allows.
    """
    if tool == BULK_SENTINEL:
        # Reaching here means a bulk action lost the inner tool that carries its
        # permission. That is a bug, and the safe reading of a bug on the write
        # path is no.
        return False

    needed = permission_for_tool(tool)
    if not needed:
        # A tool that writes but has no mapping must not fall through to "needs
        # nothing" — that is precisely how a newly added write tool becomes
        # available to everyone without anyone noticing. The invariant is
        # asserted in the tests; this enforces it at runtime too, because the
        # test only protects the tools that existed when it last ran.
        return tool not in WRITE_TOOL_NAMES
    if permissions is None:
        return False
    return "*" in permissions or needed in permissions


def can_view_invoices(permissions) -> bool:
    """Whether caller may read invoice/receivable/realized-margin figures."""
    if permissions is None:
        return False
    return "*" in permissions or "canViewInvoices" in permissions


def _deny_write_preview(tool: str, state: GraphState) -> GraphState:
    needed = permission_for_tool(tool)
    state["generation"] = (
        "You don't have permission to make that change, so I didn't create a "
        f"preview. Ask an admin for the **{needed}** permission if you need it."
    )
    state["pending_action"] = None
    state["executed_actions"] = []
    state["response_kind"] = "prose"
    state["answered_by"] = "deterministic"
    state["llm_calls"] = 0
    return state


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

_TABLE_LINE = re.compile(r"^\s*\|.*\|\s*$", re.MULTILINE)
_TAGGED_BLOCK = re.compile(r"\[(?:STATS|ACTION|PENDING):.*?\]", re.DOTALL)


def sanitize_history(history: Optional[List[Dict[str, str]]]) -> List[Any]:
    """Trim history to what actually helps the model.

    A single rendered audit table is ~800 tokens; ten turns of them crowd out the
    live data. Tables are stripped (their content is regenerated from facts
    anyway) and the transcript is capped.
    """
    if not history:
        return []
    messages: List[Any] = []
    for msg in history[-(MAX_HISTORY_TURNS * 2):]:
        role = (msg.get("role") or "").lower()
        content = msg.get("content") or ""
        content = _TAGGED_BLOCK.sub("", content)
        content = _TABLE_LINE.sub("", content)
        content = re.sub(r"\n{3,}", "\n\n", content).strip()
        if not content:
            continue
        if len(content) > MAX_HISTORY_CHARS:
            content = content[:MAX_HISTORY_CHARS].rstrip() + "..."
        if role == "user":
            messages.append(HumanMessage(content=content))
        elif role in ("assistant", "model", "ai"):
            messages.append(AIMessage(content=content))
    return messages[-(MAX_HISTORY_TURNS * 2):]


def business_context(business_type: str) -> str:
    return {
        "retail_store": "a retail store owner managing shelf stock and restocking",
        "restaurant": "a restaurant manager tracking ingredients, supplies and vendor orders",
        "clinic": "a clinic administrator managing medical consumables and equipment",
        "warehouse": "a warehouse manager handling bulk storage, zone transfers and dispatch",
        "manufacturer": "a production supervisor tracking raw materials and finished goods",
        "pharmacy": "a pharmacy owner managing medication stock, expiry and reorders",
        "ecommerce": "an e-commerce seller managing SKU stock and fulfilment levels",
    }.get(business_type, "a retail store owner managing shelf stock and restocking")


def _json(value: Any) -> str:
    try:
        return json.dumps(value, default=str, separators=(",", ":"))
    except Exception:
        return json.dumps({"error": "unserialisable result"})


async def stream_message(client: Any, messages: List[Any], tier: str) -> Any:
    """Invoke the model in streaming mode and accumulate the chunks.

    Streaming is what makes time-to-first-token ~300ms instead of the full
    generation time. Accumulating the chunks rather than using `ainvoke` means
    we still get a complete message with parsed `tool_calls` at the end, so the
    agent loop works unchanged.

    The first chunk has to arrive inside the provider timeout. A dead endpoint
    used to sit on the HTTP stack's default for 12–25s before the fallback ran.
    """
    timeout = float(getattr(llm_factory, "LLM_TIMEOUT_SECONDS", 25.0) or 25.0)
    merged = None
    stream = client.astream(messages)
    try:
        first = await asyncio.wait_for(stream.__anext__(), timeout=timeout)
        merged = first
        async for chunk in stream:
            merged = merged + chunk
    except StopAsyncIteration:
        pass
    except Exception:
        if merged is None:
            raise
    if merged is None:
        merged = await asyncio.wait_for(client.ainvoke(messages), timeout=timeout)
    llm_factory.usage.record(tier, merged)
    return merged


def _resolver(facts: InventoryFacts) -> ProductResolver:
    return resolver_for(facts)


# ---------------------------------------------------------------------------
# Read-only tool execution
# ---------------------------------------------------------------------------

_FILTERS = {
    "low_stock": lambda f: f.low_stock,
    "out_of_stock": lambda f: f.out_of_stock,
    "dead_stock": lambda f: f.dead_stock,
    "no_history": lambda f: f.untracked,
    "untracked": lambda f: f.untracked,
    "needs_reorder": lambda f: f.needs_reorder,
    "overstocked": lambda f: f.overstocked,
    "at_risk": lambda f: f.at_risk,
    "all": lambda f: f.products,
}


def run_read_tool(
    name: str,
    args: Dict[str, Any],
    facts: InventoryFacts,
    *,
    include_invoices: bool = True,
) -> Dict[str, Any]:
    resolver = _resolver(facts)

    if name == "search_products":
        limit = max(1, min(int(args.get("limit", 5) or 5), 10))
        res = resolver.resolve(str(args.get("query", "")), limit=limit)
        return {
            "status": res.status,
            "matches": [
                {**c.product.brief(), "confidence": round(c.score, 2)}
                for c in res.candidates[:limit]
            ],
        }

    if name == "get_product":
        res = resolver.resolve(str(args.get("product", "")))
        if res.status == "resolved":
            return {"status": "ok", "product": res.product.to_dict()}
        if res.status == "ambiguous":
            return {"status": "ambiguous", "candidates": res.options()}
        return {"status": "not_found", "query": args.get("product", "")}

    if name == "list_products":
        key = str(args.get("filter", "all")).lower().strip()
        limit = max(1, min(int(args.get("limit", 15) or 15), 30))
        if key == "top_sellers":
            items = sorted(
                (p for p in facts.products if p.units_out_window > 0),
                key=lambda p: -p.units_out_window,
            )
        else:
            items = _FILTERS.get(key, _FILTERS["all"])(facts)
        return {
            "filter": key,
            "count": len(items),
            "products": [p.brief() for p in items[:limit]],
        }

    if name == "inventory_summary":
        return facts.summary(include_invoices=include_invoices)

    if name == "query_inventory":
        return reasoner.query_inventory(args, facts, can_view_invoices=include_invoices)

    if name == "simulate_financial_impact":
        res = resolver.resolve(str(args.get("product", "")))
        if res.status != "resolved":
            return {"status": res.status, "candidates": res.options()}
        p = res.product
        qty = max(0, int(args.get("qty", 0) or 0))
        action = str(args.get("action_type", "reorder")).lower()
        cost = round(p.cost_price * qty, 2)
        revenue = round(p.selling_price * qty, 2)
        if action == "clearance":
            revenue = round(revenue * 0.7, 2)
        return {
            "product": p.name,
            "action": action,
            "qty": qty,
            "cash_out": cost if action == "reorder" else 0.0,
            "revenue": 0.0 if action == "reorder" else revenue,
            "gross_margin": round(revenue - cost, 2),
            "margin_pct": round(((revenue - cost) / revenue * 100), 1) if revenue else 0.0,
            "days_of_cover_after": (
                round((p.quantity + qty) / p.daily_burn_rate, 1)
                if action == "reorder" and p.daily_burn_rate > 0
                else None
            ),
        }

    return {"error": f"unknown tool: {name}"}


# ---------------------------------------------------------------------------
# 1. Router
# ---------------------------------------------------------------------------

_ANALYTICS_PATTERNS = [
    r"\b(analyz|analys|forecast|predict|trend|report|summary|stats|metric|valuation|worth)\w*\b",
    r"\b(low stock|out of stock|stockout|dead ?stock|overstock|health audit|inventory audit|audit report|reorder list|overdue|expiring batches|margin killers?)\b",
    r"\b(top\s+\d+|highest\s+stock|best[\s-]?sell\w*|slow[\s-]?moving|fastest[\s-]?moving)\b",
    r"\b(show\s+(all|inventory|products|catalog|items))\b",
    r"\b(days? of (cover|supply)|runs? out|run out|what should i (buy|order))\b",
    r"\b((is|are)?n.?t selling|not selling|hasn.?t sold|have not sold|no movement|stagnant|obsolete)\b",
    r"\b(order log|audit log|ledger|transaction history|recent actions)\b",
    r"\b(how much .* worth|total value|inventory value|capital tied)\b",
    r"\b(low stock dikhao|kam stock|stock kam|kya order|order karna|stock snapshot|"
    r"best sellers dikhao|dead stock dikhao|expiry|expiring|expire|overdue|payment due|"
    r"paisa baki|paisa baaki|margin killer|low[- ]margin|nahi bika)\b",
    r"\b(kitna stock|stock kitna|.+\s+ka stock)\b",
    r"\b(price|margin|munafa|daam|cost price|selling price)\b",
    r"\b(uska|iska|wahi)\b",
]

_EXECUTION_PATTERNS = [
    r"\b(add|deduct|remove|reduce|increase|restock|received)\b.*\b\d+\b",
    r"\b\d+\b.*\b(add|deduct|remove|reduce|increase|restock|units?)\b",
    r"\b(update stock|create po|purchase order|transfer stock|set threshold|set alert|raise a po)\b",
    r"\b(reorder|order|move|audit)\b.*\b(units?|qty|quantity|pieces?)\b",
    r"\b(order|add|restock)\b.*\b\d+\b",
    r"\b\d+\s+more\b",
    r"\b(make it|change it to|change that to)\b.*\b\d+\b",
    r"\b(set|change)\b.*\b(threshold|minimum|min level|reorder point)\b",
    # Creating a product often carries no number at all, so the quantity-based
    # patterns above never fire for it.
    r"\b(add|create|register|make|new)\b.*\b(product|item|sku|article)\b",
    r"\b(add|create)\s+(a\s+)?new\b",
]

_CLASSIFY_PROMPT = (
    "Classify this inventory assistant request into exactly one intent.\n"
    "EXECUTION: the user wants to change data (stock levels, purchase orders, "
    "transfers, audits, thresholds).\n"
    "ANALYTICS: the user wants numbers, lists, reports, forecasts or "
    "recommendations derived from inventory data.\n"
    "KNOWLEDGE: general questions, advice, or anything else.\n"
    "Reply with one word: EXECUTION, ANALYTICS or KNOWLEDGE."
)

_route_cache: Dict[str, str] = {}
_ROUTE_CACHE_MAX = 500


async def _classify_with_llm(question: str) -> Tuple[str, str]:
    key = " ".join(question.lower().split())[:200]
    cached = _route_cache.get(key)
    if cached:
        return cached, "llm_cache"

    client = llm_factory.get_llm(llm_factory.ROUTER, temperature=0.0)
    if client is None:
        return "KNOWLEDGE", "default"

    try:
        timeout = float(getattr(llm_factory, "LLM_TIMEOUT_SECONDS", 25.0) or 25.0)
        response = await asyncio.wait_for(
            client.ainvoke(
                [SystemMessage(content=_CLASSIFY_PROMPT), HumanMessage(content=question)]
            ),
            timeout=timeout,
        )
        llm_factory.usage.record(llm_factory.ROUTER, response)
        text = str(getattr(response, "content", "")).upper()
        intent = next(
            (i for i in ("EXECUTION", "ANALYTICS", "KNOWLEDGE") if i in text),
            "KNOWLEDGE",
        )
    except Exception as exc:
        print(f"[router] classification failed: {exc}")
        return "KNOWLEDGE", "default"

    if len(_route_cache) >= _ROUTE_CACHE_MAX:
        _route_cache.clear()
    _route_cache[key] = intent
    return intent, "llm"


_UNDERSTOOD_AS = {
    "EXECUTION": "a change to make",
    "ANALYTICS": "a question about your stock",
    "KNOWLEDGE": "a general question",
}


async def router_node(state: GraphState) -> GraphState:
    """Work out what was asked, and which agent should answer it."""
    state = await _route(state)
    plan = state.get("plan")
    detail = reasoner.describe(plan) if plan is not None else ""
    if state.get("action") is not None:
        detail = state["action"].action.name.replace("_", " ")
    await _trace(
        state,
        "Understood your question",
        detail=detail or _UNDERSTOOD_AS.get(state.get("intent", ""), ""),
        kind="route",
    )
    return state


def _heard_change(state: GraphState, outstanding: Optional[Dict[str, Any]]) -> Optional["stock_talk.Change"]:
    """A stock change in what was just said: a new one, an answer, or a correction."""
    heard, facts = state.get("heard"), state.get("facts")
    if heard is None or facts is None:
        return None
    question = state.get("question", "")
    if outstanding:
        if is_confirmation(question) or is_cancellation(question):
            return None
        tool = outstanding.get("tool")
        if tool == stock_talk.TOOL:
            change = stock_talk.answer(outstanding, heard, facts)
            if change is not None:
                return change
        elif tool in {"update_stock", "create_purchase_order", BULK_SENTINEL}:
            change = stock_talk.amend(outstanding, heard, facts)
            if change is not None:
                return change
        else:
            return None                      # another question is open; this answers it
    if _NEW_PRODUCT_RE.search(question) or bulk.parse(question, facts) is not None or bulk.is_bulk_write(question):
        return None
    if state.get("client_actions") and actions.read(question, facts) is not None:
        return None
    if state.get("pronoun_status") in {"ambiguous", "unresolved"}:
        return None
    memory = state.get("memory")
    listed = len(getattr(memory, "last_list", None) or []) > 1
    focus = memory.focus_product(facts) if memory is not None and not listed else None
    return stock_talk.read(heard, facts, focus)


async def _route(state: GraphState) -> GraphState:
    question = state.get("question", "")
    q = question.lower().strip()
    company_id = state.get("company_id", "default")
    session_id = state.get("session_id", "default")

    if state.get("declined"):
        state["intent"] = "EXECUTION"
        state["route_source"] = "memory"
        return state
    outstanding = pending_actions.get(company_id, session_id)
    change = await asyncio.to_thread(_heard_change, state, outstanding)
    if change is not None:
        state["change"] = change
        state["intent"] = "EXECUTION"
        state["route_source"] = "spoken"
        return state
    if outstanding and outstanding.get("tool") == stock_talk.TOOL:
        if is_cancellation(question) or is_confirmation(question):
            state["intent"] = "EXECUTION"
            state["route_source"] = "pending"
            return state
        # They have moved on; the half-said change goes with the subject.
        pending_actions.clear(company_id, session_id)
        outstanding = None
    if outstanding:
        # While a "which product did you mean?" question is open, the reply is
        # usually a bare barcode or name — which on its own looks like a lookup.
        # It has to reach the execution agent or the pending action is stranded.
        if outstanding.get("tool") == LOCATION_QUESTION:
            if _named_location(question, outstanding) or is_confirmation(q) or is_cancellation(q):
                state["intent"] = "EXECUTION"
                state["route_source"] = "pending"
                return state
            # They have moved on. A shelf named later is not an answer to this.
            pending_actions.clear(company_id, session_id)
            outstanding = None
        elif outstanding.get("tool") == actions.QUESTION:
            facts = state.get("facts") or await asyncio.to_thread(fact_store.get, company_id)
            state["facts"] = facts
            state["action"] = actions.resume(outstanding, question, facts)
            if state["action"] is not None or is_cancellation(q):
                state["intent"] = "EXECUTION"
                state["route_source"] = "pending"
                return state
            pending_actions.clear(company_id, session_id)
            outstanding = None
        elif outstanding.get("tool") in ("__clarify__", "__new_product__"):
            state["intent"] = "EXECUTION"
            state["route_source"] = "pending"
            return state
        # Otherwise a confirmation or cancellation only means anything against
        # a live preview.
        if outstanding and (is_confirmation(q) or is_cancellation(q) or is_preview_edit(q)):
            state["intent"] = "EXECUTION"
            state["route_source"] = "pending"
            return state

    if state.get("pronoun_status") in {"ambiguous", "unresolved"}:
        # Follow-ups still need a routed intent; the agent will ask which SKU.
        state["intent"] = (
            "EXECUTION"
            if any(re.search(p, q) for p in _EXECUTION_PATTERNS)
            else "ANALYTICS"
        )
        state["route_source"] = "memory"
        return state

    # Something the app can do for them: "Sharma paid 5000", "remind Patel".
    if state.get("client_actions"):
        facts = state.get("facts") or await asyncio.to_thread(fact_store.get, company_id)
        state["facts"] = facts
        state["action"] = actions.read(question, facts)
        if state["action"] is not None:
            state["intent"] = "EXECUTION"
            state["route_source"] = "action"
            return state

    if state.get("facts") is not None and bulk.is_hindi_write(question, state["facts"]):
        state["intent"] = "EXECUTION"
        state["route_source"] = "bulk"
        return state

    # Anything the planner can read as a question over the shop's own data is
    # one, whatever words it shares with a command: "low stock in Dairy" is not
    # an instruction to *stock in*, and "products under 10 units" adds nothing.
    if not planner.is_write(question):
        facts = state.get("facts") or await asyncio.to_thread(fact_store.get, company_id)
        state["facts"] = facts
        plan = planner.plan(question, graph_for(facts), state.get("history"))
        state["plan"] = plan
        if plan.specific or (plan.multipart and any(q.understood for q in plan.queries)):
            state["intent"] = "ANALYTICS"
            state["route_source"] = "planner"
            return state

    # A bulk instruction ("restock everything that's low") carries no quantity
    # and no product name, so the execution patterns miss it and the analytics
    # patterns claim it — the user got a report back instead of the change they
    # asked for.
    if bulk.is_bulk_write(q):
        state["intent"] = "EXECUTION"
        state["route_source"] = "bulk"
        return state

    if any(re.search(p, q) for p in _EXECUTION_PATTERNS):
        state["intent"] = "EXECUTION"
        state["route_source"] = "regex"
        return state

    if any(re.search(p, q) for p in _ANALYTICS_PATTERNS):
        state["intent"] = "ANALYTICS"
        state["route_source"] = "regex"
        return state

    # Short pleasantries never need a model call.
    if len(q) < 4 or q in {
        "hi", "hey", "hello", "thanks", "thank you", "ok",
        "namaste", "namaskar", "shukriya", "kaise ho",
    }:
        state["intent"] = "KNOWLEDGE"
        state["route_source"] = "regex"
        return state

    # "Are you dumb" and "what's trending in the market" are both answered
    # without a model. Classifying them first only spends a call to arrive at
    # the same place — and a classifier failure sent them to a stock summary,
    # which is how the same rejected table got printed three times.
    if deterministic.is_frustrated(q) or deterministic.external_topic(q):
        state["intent"] = "KNOWLEDGE"
        state["route_source"] = "regex"
        return state

    # Every word is accounted for, so there is nothing for a model to classify.
    plan = state.get("plan")
    if plan is not None and all(q.understood for q in plan.queries):
        state["intent"] = "ANALYTICS"
        state["route_source"] = "planner"
        return state

    intent, source = await _classify_with_llm(question)
    state["intent"] = intent
    state["route_source"] = source
    return state


# ---------------------------------------------------------------------------
# 2. Retrieve — build the fact context for this turn
# ---------------------------------------------------------------------------

def _workspace_block(facts: InventoryFacts) -> str:
    """How *this* company's data is set up.

    The agent used to see stock numbers and nothing else, so it invented shelf
    names, categories and units that no screen in the app would ever match, and
    it could not answer "how is my inventory organised?" at all. This is the
    vocabulary and the rules the rest of the app runs on.
    """
    s = facts.summary()
    lines = [f"WORKSPACE SETUP ({s['total_products']} products):"]

    locations = facts.known_locations
    if locations:
        lines.append(
            f"- Locations ({len(locations)}): "
            + ", ".join(locations[:20])
            + (" …" if len(locations) > 20 else "")
        )
    else:
        lines.append("- Locations: none configured yet.")

    categories = sorted({(p.category or "").strip() for p in facts.products} - {""})
    for c in facts.categories or []:
        name = str(c.get("name", "")).strip()
        if name and name not in categories:
            categories.append(name)
    if categories:
        lines.append(
            f"- Categories ({len(categories)}): "
            + ", ".join(categories[:20])
            + (" …" if len(categories) > 20 else "")
        )

    units = sorted({(p.unit or "").strip() for p in facts.products} - {""})
    if units:
        lines.append("- Units in use: " + ", ".join(units[:12]))

    vendors = sorted({(p.vendor_name or "").strip() for p in facts.products} - {""})
    if vendors:
        lines.append(
            f"- Suppliers ({len(vendors)}): "
            + ", ".join(vendors[:12])
            + (" …" if len(vendors) > 12 else "")
        )

    lines.append(
        "- 'Low stock' means quantity at or below that product's own threshold; "
        "'out of stock' means zero. Each product carries its own threshold."
    )
    lines.append(
        f"- Demand, burn rate and days of cover come from recorded stock "
        f"movements over the last {facts.window_days} days; "
        f"{s['history_coverage_pct']}% of products have any."
    )
    if money.symbol():
        lines.append(f"- Amounts are in {money.symbol()}. Write it before every amount.")
    if s["held_units"]:
        lines.append(
            f"- {s['held_units']} units are held/reserved against open orders and "
            "are not freely available."
        )
    return "\n".join(lines)


async def retrieve_node(state: GraphState) -> GraphState:
    company_id = state.get("company_id", "default")
    question = state.get("question", "")
    intent = state.get("intent", "KNOWLEDGE")

    facts = state.get("facts") or await asyncio.to_thread(fact_store.get, company_id)
    state["facts"] = facts

    focus: List[ProductFact] = []
    allow_invoices = can_view_invoices(state.get("permissions"))
    blocks: List[str] = [
        facts.summary_line(include_invoices=allow_invoices),
        _workspace_block(facts),
    ]

    provided = (state.get("provided_context") or "").strip()
    if provided and "[REAL_USER_CATALOG:" not in provided:
        blocks.append(f"CLIENT CONTEXT:\n{provided[:800]}")

    if intent == "EXECUTION":
        # The whole point: give the agent the exact SKUs this request is about,
        # with live numbers, so it never has to guess a barcode.
        # Hand the resolver the raw question. It strips command words itself
        # for name matching, but only after checking barcodes against the
        # untouched tokens — and `strip_command_words` removes every numeric
        # token, barcodes included. Pre-stripping made it impossible to
        # disambiguate duplicate names by barcode, which is the only thing that
        # tells them apart.
        focused = state.get("focus_product")
        if focused is not None:
            focus = [focused]
        elif question.strip():
            resolution = _resolver(facts).resolve(question, limit=5)
            focus = [c.product for c in resolution.candidates]
            state["clarification_options"] = (
                resolution.options() if resolution.status == "ambiguous" else None
            )
        if not focus:
            focus = sorted(facts.products, key=lambda p: p.days_of_supply)[:8]
        blocks.append(
            "PRODUCTS MATCHING THIS REQUEST (use these exact names/barcodes):\n"
            + "\n".join(p.context_line() for p in focus[:MAX_CONTEXT_PRODUCTS])
        )
        # Creating or moving stock means choosing from the company's own
        # vocabulary — the setup block above lists it, and nothing outside it
        # is valid.
        blocks.append(
            "Locations, categories and units must come from WORKSPACE SETUP "
            "above, spelled exactly as listed. Never invent one."
        )

    elif intent == "ANALYTICS":
        priority = facts.needs_reorder[:10] + facts.dead_stock[:5]
        seen = set()
        focus = [p for p in priority if not (p.id in seen or seen.add(p.id))]
        if focus:
            blocks.append(
                "PRIORITY ITEMS:\n"
                + "\n".join(p.context_line() for p in focus[:MAX_CONTEXT_PRODUCTS])
            )

    else:  # KNOWLEDGE
        if question.strip():
            candidates = _resolver(facts).search(question, limit=5)
            focus = [c.product for c in candidates if c.score >= 0.5][:5]
        if focus:
            blocks.append(
                "RELEVANT PRODUCTS:\n" + "\n".join(p.context_line() for p in focus)
            )

    state["focus"] = focus
    state["context_block"] = "\n\n".join(b for b in blocks if b)
    return state


# ---------------------------------------------------------------------------
# 3. Execution agent
# ---------------------------------------------------------------------------

_PREVIEW_LABELS = {
    "create_product": "Add new product",
    "update_stock": "Update stock",
    "create_purchase_order": "Create purchase order",
    "transfer_stock": "Transfer stock",
    "audit_inventory": "Audit stock count",
    "set_reorder_threshold": "Change reorder threshold",
}


def _build_new_product_preview(args: Dict[str, Any], facts: InventoryFacts) -> str:
    """Show exactly what will be created, so nothing is silently assumed."""
    rows = [
        f"| **Name** | **{args.get('name', '')}** |",
        "| **Action** | **Add new product** |",
        f"| **Opening stock** | **{args.get('quantity', 0)} {args.get('unit') or 'pcs'}** |",
        f"| **Location** | {args.get('location') or '-'} |",
    ]
    for label, key in (
        ("Barcode", "barcode"), ("Category", "category_name"), ("Brand", "brand"),
        ("Size", "size"), ("Supplier", "vendor_name"),
    ):
        if args.get(key):
            rows.append(f"| **{label}** | {args[key]} |")
    if args.get("cost_price"):
        rows.append(f"| **Cost price** | {money.money(float(args['cost_price']))} |")
    if args.get("selling_price"):
        rows.append(f"| **Selling price** | {money.money(float(args['selling_price']))} |")
    rows.append(f"| **Low-stock alert** | {args.get('low_stock_threshold', 10)} |")

    blank = [
        label for label, key in
        (("category", "category_name"), ("cost price", "cost_price"),
         ("selling price", "selling_price"), ("barcode", "barcode"))
        if not args.get(key)
    ]
    table = "\n".join(["| Detail | Information |", "| :--- | :--- |"] + rows)
    note = ""
    if blank:
        note = (
            "\n\n> Left blank: " + ", ".join(blank) +
            ". You can add them now or edit the product later."
        )
    return (
        "### Confirm new product\n\nThis will add a product to your catalog.\n\n"
        + table + note + "\n\nReply **Confirm** to create it, or **Cancel** to discard."
    )


_PACKED_QUANTITY = {"update_stock": "qty_change", "create_purchase_order": "reorder_qty"}


def _in_base_units(
    tool: str, product: ProductFact, args: Dict[str, Any], question: str
) -> Dict[str, Any]:
    """Re-express a quantity said in packs in the product's base unit.

    The ledger counts pieces and people count boxes: "add 2 boxes" of a
    ten-to-a-box product is 20. The model may pass the unit it heard or may
    not, so the sentence is read too. When the sentence names a number of
    packs, only that number is converted — a model that already did the
    multiplication (qty 20 for "2 boxes") is not multiplied again.
    """
    key = _PACKED_QUANTITY.get(tool)
    if key is None or not product.has_pack or args.get("entered_as"):
        return args
    try:
        qty = int(args.get(key, 0))
    except (TypeError, ValueError):
        return args
    said = units.packs_said(question, product.pack_unit)
    if said is not None:
        if said != abs(qty):
            return args
    elif not units.names_unit(str(args.get("unit", "")), product.pack_unit):
        return args
    base = qty * product.units_per_pack
    converted = dict(args)
    converted[key] = base
    converted["entered_as"] = (
        f"{abs(qty)} {product.pack_unit} = {abs(base)} {product.unit}"
    )
    return converted


def _build_preview(tool: str, product: ProductFact, args: Dict[str, Any]) -> str:
    rows = [
        f"| **Product** | **{product.name}** |",
        f"| **Barcode** | `{product.barcode}` |",
        f"| **Action** | **{_PREVIEW_LABELS.get(tool, tool)}** |",
    ]
    # The change in one sentence: it is what gets said aloud before a yes.
    hinglish = language.is_hinglish("")
    ask = persona.go_ahead(hinglish)
    said = f"{_PREVIEW_LABELS.get(tool, tool)}: **{product.name}**. {ask}"

    if tool == "update_stock":
        delta = int(args.get("qty_change", 0))
        projected = max(0, product.quantity + delta)
        said = persona.propose("in" if delta >= 0 else "out", product.name, abs(delta), projected, "", hinglish)
        rows += [
            f"| **Current stock** | {product.quantity} units |",
            f"| **Change** | **{delta:+d} units** |",
            f"| **Projected stock** | **{projected} units** |",
        ]
        if args.get("entered_as"):
            rows.append(f"| **Entered** | {args['entered_as']} |")
        target = (args.get("location") or product.location or "").strip()
        if target:
            at = product.location_quantities.get(target)
            rows.append(
                f"| **Location** | {target}"
                + (f" ({at} units there now)" if at is not None else "")
                + " |"
            )
        if product.held_quantity:
            rows.append(f"| **Held / reserved** | {product.held_quantity} units |")
        if delta < 0 and product.available_qty < abs(delta):
            rows.append(
                f"| **Warning** | only {product.available_qty} units are unreserved |"
            )
    elif tool == "create_purchase_order":
        qty = int(args.get("reorder_qty", 0))
        cost = money.money(qty * product.cost_price) if product.cost_price else ""
        said = persona.propose("order", product.name, qty, None, cost, hinglish)
        rows += [
            f"| **Order quantity** | **{qty} units** |",
            *(
                [f"| **Entered** | {args['entered_as']} |"]
                if args.get("entered_as")
                else []
            ),
            f"| **Unit cost** | {money.money(product.cost_price)} |",
            f"| **Total cost** | **{money.money(qty * product.cost_price)}** |",
            f"| **Supplier** | {args.get('supplier_name') or product.vendor_name or 'Default Supplier'} |",
            f"| **Lead time** | {product.lead_time_days} days |",
        ]
    elif tool == "transfer_stock":
        said = (
            f"Move **{args.get('qty', 0)} units** of **{product.name}** from "
            f"{args.get('from_location', '-')} to {args.get('to_location', '-')}. {ask}"
        )
        rows += [
            f"| **From** | {args.get('from_location', '-')} |",
            f"| **To** | {args.get('to_location', '-')} |",
            f"| **Quantity** | **{args.get('qty', 0)} units** |",
        ]
    elif tool == "audit_inventory":
        counted = int(args.get("actual_stock", 0))
        said = f"Set **{product.name}** to the counted **{counted} units**. {ask}"
        rows += [
            f"| **System stock** | {product.quantity} units |",
            f"| **Counted** | **{counted} units** |",
            f"| **Discrepancy** | **{counted - product.quantity:+d} units** |",
        ]
    elif tool == "set_reorder_threshold":
        said = f"Set the minimum for **{product.name}** to **{args.get('new_threshold', 0)}**. {ask}"
        rows += [
            f"| **Current threshold** | {product.min_threshold} |",
            f"| **New threshold** | **{args.get('new_threshold', 0)}** |",
        ]

    table = "\n".join(["| Detail | Information |", "| :--- | :--- |"] + rows)
    return (
        "### Confirm this change\n\n"
        f"{said}\n\n"
        + table
        + "\n\nReply **Confirm** to apply, or **Cancel** to discard."
    )


_QTY_RE = re.compile(r"\b(\d{1,5})\b")
_UNIT_QTY_RE = re.compile(
    r"\b(\d{1,5})\s*(?:units?|pcs|pieces?|nos|boxes?|packs?|strips?|"
    r"bottles?|tubes?|vials?|kgs?|litres?|liters?)\b",
    re.IGNORECASE,
)
_VERB_QTY_RE = re.compile(
    r"\b(?:add|added|deduct|remove|reduce|increase|restock|received|"
    r"order|reorder)\s+(\d{1,5})\b",
    re.IGNORECASE,
)


def _write_quantity(text: str) -> Optional[int]:
    """The quantity a write instruction named, ignoring numbers in product names.

    "Add 2 boxes of Floor Tile 600x600" contains three numbers. Taking the
    first one happens to work here; taking the first one in "Floor Tile
    600x600, add 2 boxes" would move 600 pieces. A number next to a unit, or
    right after the verb, is the count. Anything still ambiguous is left for
    the model.
    """
    q = text or ""
    match = _UNIT_QTY_RE.search(q)
    if match:
        return int(match.group(1))
    match = _VERB_QTY_RE.search(q)
    if match:
        return int(match.group(1))
    numbers = [int(n) for n in _QTY_RE.findall(q.lower()) if len(n) < 6]
    if len(numbers) == 1:
        return numbers[0]
    return None


def _stock_intent(text: str) -> Optional[Tuple[str, Dict[str, Any]]]:
    """Recover the action a message asked for, ignoring which product it named.

    Used when the user answers a "which one did you mean?" question: the reply
    is just a barcode, so the quantity and direction have to come from the
    original request or the intent is silently lost. The same parse also
    previews an unambiguous first-turn write without a model call.
    """
    q = (text or "").lower()
    qty = _write_quantity(text)
    if qty is None:
        return None

    if any(w in q for w in ("purchase order", "create po", "raise a po", "reorder", "order")):
        return "create_purchase_order", {"reorder_qty": qty, "supplier_name": ""}
    if any(w in q for w in ("deduct", "remove", "reduce", "subtract", "sold", "damaged", "minus")):
        return "update_stock", {"qty_change": -qty, "reason": "AI adjustment"}
    if any(w in q for w in ("add", "increase", "restock", "received", "plus")):
        return "update_stock", {"qty_change": qty, "reason": "AI adjustment"}
    return None


def _settled_location(product: ProductFact, question: str) -> Optional[str]:
    """The location a write should use, or None when the model still has to ask.

    A product sitting in one place needs no question. A product split across
    shelves does, unless the instruction already named exactly one of them.
    """
    locations = [loc for loc in (product.location_quantities or {}) if loc]
    if len(locations) <= 1:
        return locations[0] if locations else ""
    named = [loc for loc in locations if loc.lower() in (question or "").lower()]
    if len(named) == 1:
        return named[0]
    return None


# A write waiting to be told which shelf it happens at.
LOCATION_QUESTION = "__location__"


def _named_location(text: str, pending: Dict[str, Any]) -> Optional[str]:
    """The shelf a reply picked, or None when it did not pick exactly one."""
    said = " ".join((text or "").lower().split())
    names = [str(o.get("name") or "") for o in pending.get("options") or []]
    named = [n for n in names if n.lower() == said] or [n for n in names if n and n.lower() in said]
    if len(named) == 1:
        return named[0]
    tokens = hearing.plain(text).split()
    by_sound = [
        n for n in names
        if any(hearing.alike(t, w) >= 0.8 for t in tokens for w in hearing.words(n) if w not in hearing.COMMON_WORDS)
    ]
    if len(by_sound) == 1:
        return by_sound[0]
    if len(tokens) <= 4:
        for at, ordinal in enumerate(stock_talk._ORDINALS):
            if set(tokens) & ordinal and at < len(names):
                return names[at]
    return None


def _ask_location(state: GraphState, pending: Dict[str, Any]) -> GraphState:
    import language

    delta = int((pending.get("args") or {}).get("qty_change") or 0)
    name = pending.get("product_name", "")
    if language.is_hinglish(state.get("original_question") or state.get("question") or ""):
        text = (
            f"**{name}** ek se zyada jagah rakha hai. **{abs(delta)}** kahan "
            f"{'add' if delta >= 0 else 'kam'} karun?"
        )
    elif delta >= 0:
        text = f"**{name}** is kept in more than one place. Where should I add the **{delta}**?"
    else:
        text = f"**{name}** is kept in more than one place. Where should I take the **{-delta}** from?"
    state["generation"] = text
    state["clarification_options"] = pending.get("options")
    state["pending_action"] = None
    state["response_kind"] = "clarification"
    state["executed_actions"] = []
    state["answered_by"] = "deterministic"
    state["llm_calls"] = 0
    return state


def _preview_write(
    state: GraphState,
    tool: str,
    product: ProductFact,
    args: Dict[str, Any],
    question: str,
    company_id: str,
    session_id: str,
) -> GraphState:
    """Preview one product's write, first asking for the shelf if it matters.

    Only a stock change happens at a shelf. A purchase order does not, so it is
    never held up by a product being kept in two places.
    """
    args = _in_base_units(tool, product, args, question)
    if tool == "update_stock" and not args.get("location"):
        location = _settled_location(product, question)
        if location is None:
            pending = {
                "tool": LOCATION_QUESTION,
                "action_tool": tool,
                "args": args,
                "barcode": product.barcode,
                "product_id": product.id,
                "product_name": product.name,
                "options": [
                    {"name": name, "stock": units}
                    for name, units in product.location_quantities.items()
                    if name
                ],
            }
            pending_actions.put(company_id, session_id, pending)
            return _ask_location(state, pending)
        if location:
            args = {**args, "location": location}

    pending_actions.clear(company_id, session_id)
    state["clarification_options"] = None
    state["executed_actions"] = []
    state["answered_by"] = "deterministic"
    state["llm_calls"] = 0
    verdict = _guardrail_check(tool, product, args)
    if verdict is not None and not verdict.passed:
        state["generation"] = "I stopped that action: " + " ".join(verdict.reasons)
        state["response_kind"] = "prose"
        return state

    action = {
        "tool": tool,
        "args": args,
        "barcode": product.barcode,
        "product_id": product.id,
        "product_name": product.name,
    }
    if verdict is not None and verdict.requires_human_approval and verdict.reasons:
        action["warning"] = " ".join(verdict.reasons)
    state["pending_action"] = _arm_pending(company_id, session_id, action, product)
    state["generation"] = _build_preview(tool, product, args)
    if verdict is not None and verdict.requires_human_approval and verdict.reasons:
        state["generation"] += "\n\n> Note: " + " ".join(verdict.reasons)
    state["response_kind"] = "preview"
    return state


def _card_fields(tool: str, product: ProductFact, args: Dict[str, Any]) -> Dict[str, Any]:
    """The same preview as ``_build_preview``, as a card instead of a table."""
    unit = product.unit or "units"
    fields: List[Tuple[str, str]] = []
    title, confirm = _PREVIEW_LABELS.get(tool, tool), "Confirm"
    if tool == "update_stock":
        delta = int(args.get("qty_change") or 0)
        title = f"{'Add' if delta >= 0 else 'Remove'} {abs(delta)} {'to' if delta >= 0 else 'from'} {product.name}"
        confirm = "Add stock" if delta >= 0 else "Remove stock"
        fields.append(("Stock", f"{product.quantity} → {max(0, product.quantity + delta)} {unit}"))
        place = (args.get("location") or product.location or "").strip()
        if place:
            fields.append(("Location", place))
        if delta < 0 and product.available_qty < -delta:
            fields.append(("Careful", f"only {product.available_qty} are not reserved"))
    elif tool == "create_purchase_order":
        qty = int(args.get("reorder_qty") or 0)
        title, confirm = f"Order {qty} {product.name}", "Create order"
        fields += [
            ("Supplier", args.get("supplier_name") or product.vendor_name or "Default supplier"),
            ("Cost", money.money(qty * product.cost_price) if product.cost_price else "No cost price set"),
            ("Arrives in", f"about {product.lead_time_days} days"),
        ]
    elif tool == "transfer_stock":
        title, confirm = f"Move {args.get('qty', 0)} {product.name}", "Move stock"
        fields.append(("Route", f"{args.get('from_location', '-')} → {args.get('to_location', '-')}"))
    elif tool == "audit_inventory":
        counted = int(args.get("actual_stock") or 0)
        title, confirm = f"Correct count of {product.name}", "Save count"
        fields.append(("Stock", f"{product.quantity} → {counted} {unit}"))
    elif tool == "set_reorder_threshold":
        title, confirm = f"Change minimum of {product.name}", "Save"
        fields.append(("Minimum", f"{product.min_threshold} → {args.get('new_threshold', 0)}"))
    if args.get("entered_as"):
        fields.append(("Entered", str(args["entered_as"])))
    return {
        "title": title,
        "confirm_label": confirm,
        "fields": [{"label": label, "value": str(value)} for label, value in fields],
    }


def _arm_pending(
    company_id: str,
    session_id: str,
    action: Dict[str, Any],
    product: Optional[ProductFact] = None,
) -> Dict[str, Any]:
    """Park a preview and return the stamped action the client will confirm."""
    parked = dict(action)
    if product is not None:
        tool = parked.get("tool")
        args = parked.get("args") or {}
        before = int(product.quantity)
        after = before
        unit = product.unit or "units"
        if tool == "update_stock":
            after = max(0, before + int(args.get("qty_change") or 0))
        elif tool == "audit_inventory":
            after = int(args.get("actual_stock") or before)
        elif tool == "set_reorder_threshold":
            before = int(product.min_threshold)
            after = int(args.get("new_threshold") or before)
            unit = "threshold"
        parked = attach_stock_preview(
            parked,
            before=before,
            after=after,
            unit=unit,
            entered_as=args.get("entered_as"),
        )
        parked["product_name"] = parked.get("product_name") or product.name
        parked["barcode"] = parked.get("barcode") or product.barcode
        parked["product_id"] = parked.get("product_id") or product.id
        parked.update(_card_fields(str(tool), product, args))
    return pending_actions.put(company_id, session_id, parked)


def _pronoun_reply(state: GraphState) -> Optional[GraphState]:
    """Ask which SKU a pronoun meant, instead of guessing."""
    status = state.get("pronoun_status")
    if status not in {"ambiguous", "unresolved"}:
        return None
    import language
    from memory import clarification_text, unresolved_text

    original = state.get("original_question") or state.get("question") or ""
    hinglish = language.is_hinglish(original)
    if status == "ambiguous":
        options = list(state.get("pronoun_options") or [])
        state["generation"] = clarification_text(options, hinglish)
        state["clarification_options"] = options
        state["response_kind"] = "clarification"
    else:
        state["generation"] = unresolved_text(hinglish)
        state["response_kind"] = "prose"
    state["executed_actions"] = []
    state["answered_by"] = "deterministic"
    state["llm_calls"] = 0
    return state


def _edit_pending_preview(
    pending: Dict[str, Any],
    question: str,
    facts: InventoryFacts,
    state: GraphState,
    company_id: str,
    session_id: str,
) -> Optional[GraphState]:
    """Replace a live preview's quantity and require a fresh confirmation."""
    qty = preview_edit_quantity(question)
    if qty is None:
        return None
    tool = pending.get("tool")
    if tool in {"__clarify__", "__new_product__", LOCATION_QUESTION, actions.QUESTION, None}:
        return None
    if pending.get("runs") == "app":
        draft = actions.revise(pending, qty, facts)
        if draft is None:
            return None
        return _propose(state, draft, facts, company_id, session_id)

    args = dict(pending.get("args") or {})
    product = None
    if tool != "__bulk__":
        product = facts.lookup(pending.get("barcode") or "") or facts.by_id(
            pending.get("product_id") or ""
        )
        if product is None:
            state["generation"] = (
                f"**{pending.get('product_name', 'That product')}** is no longer "
                "in your catalog, so I dropped the preview."
            )
            pending_actions.clear(company_id, session_id)
            state["pending_action"] = None
            state["executed_actions"] = []
            state["response_kind"] = "prose"
            state["answered_by"] = "pending"
            return state

    if tool == "update_stock":
        old = int(args.get("qty_change") or 0)
        args["qty_change"] = qty if old >= 0 else -qty
    elif tool == "create_purchase_order":
        args["reorder_qty"] = qty
    elif tool == "audit_inventory":
        args["actual_stock"] = qty
    elif tool == "transfer_stock":
        args["qty"] = qty
    elif tool == "set_reorder_threshold":
        args["new_threshold"] = qty
    elif tool == "__bulk__":
        args["qty_change"] = qty if int(args.get("qty_change") or 1) >= 0 else -qty
        if "reorder_qty" in args:
            args["reorder_qty"] = qty
        if "actual_stock" in args:
            args["actual_stock"] = qty
        if "new_threshold" in args:
            args["new_threshold"] = qty
    else:
        return None

    rebuilt = dict(pending)
    rebuilt["args"] = args
    for key in ("action_id", "expires_at", "preview"):
        rebuilt.pop(key, None)

    pending_actions.clear(company_id, session_id)
    stamped = _arm_pending(company_id, session_id, rebuilt, product)
    state["pending_action"] = stamped
    if product is not None:
        state["generation"] = _build_preview(tool, product, args)
    else:
        state["generation"] = (
            f"Updated the preview to **{qty}**. Reply **Confirm** to apply, "
            "or **Cancel** to discard."
        )
        state["response_kind"] = "bulk_preview"
        state["items"] = rebuilt.get("targets")
    if product is not None:
        state["response_kind"] = "preview"
    state["executed_actions"] = []
    state["answered_by"] = "pending"
    state["llm_calls"] = 0
    return state


def _preview_settled_write(
    question: str,
    facts: InventoryFacts,
    state: GraphState,
    company_id: str,
    session_id: str,
) -> Optional[GraphState]:
    """Preview an unambiguous single-product write without calling a model.

    Bulk writes, new products and "which one did you mean?" already settle
    this way. A first-turn "add 2 boxes of Floor Tile 600x600" is the same
    shape: the resolver knows the SKU, `_stock_intent` knows the verb and
    count, and `_in_base_units` turns packs into pieces. Anything those three
    cannot settle still goes to the model.
    """
    intent = _stock_intent(question)
    if intent is None:
        return None

    resolution = _resolver(facts).resolve(question, limit=5)
    if resolution.status != "resolved" or resolution.product is None:
        return None

    tool, args = intent
    if not may_run_tool(tool, state.get("permissions")):
        return _deny_write_preview(tool, state)
    return _preview_write(
        state, tool, resolution.product, args, question, company_id, session_id
    )


_NEW_PRODUCT_RE = re.compile(
    r"\b(?:add|create|register|make)\b[^.]*?\bnew\b|\b(?:add|create|register)\s+(?:a\s+)?(?:new\s+)?(?:product|item|sku)\b",
    re.IGNORECASE,
)
_NAME_RE = re.compile(
    # "add a new product called X" puts two keywords in front of the name, so
    # the lead-in is consumed explicitly rather than captured with it.
    r"(?:called|named|name[d:]?|product|item|sku)\s+"
    r"(?:called\s+|named\s+)?[\"']?([A-Za-z0-9][^\"'\n,.]{2,60})[\"']?",
    re.IGNORECASE,
)
_MONEY_RE = re.compile(
    r"\b(cost|buy|purchase|sell(?:ing)?|retail|mrp|price)\w*\s*(?:price\s*)?(?:is|=|:|at)?\s*"
    r"(?:rs\.?|inr|₹|\$)?\s*(\d+(?:\.\d+)?)",
    re.IGNORECASE,
)
_UNIT_WORDS = ("pcs", "piece", "box", "tube", "bottle", "strip", "pack", "vial", "kg", "litre", "liter")


def _extract_product_fields(
    text: str, facts: InventoryFacts, have_name: bool
) -> Dict[str, Any]:
    """Pull whatever product details a message contains.

    Collecting a new product is driven from here rather than left to the model.
    Asked to gather fields conversationally the model tends to ask its own
    questions without ever calling the tool, so the draft is never recorded and
    every answer is read as a fresh, contextless request.
    """
    found: Dict[str, Any] = {}
    raw = text or ""
    low = raw.lower()

    if not have_name:
        m = _NAME_RE.search(raw)
        if m:
            name = m.group(1).strip().rstrip(" .,")
            # Drop a trailing quantity phrase caught by the greedy name match.
            name = re.sub(r"\s+\d+\s*(?:units?|pcs|nos)?$", "", name, flags=re.I).strip()
            if len(name) > 2:
                found["name"] = name

    qty = re.search(r"\b(\d{1,6})\s*(?:units?|pcs|nos|pieces?)\b", low) or re.search(
        r"^\s*(\d{1,6})\s*$", low
    )
    if qty:
        found["quantity"] = int(qty.group(1))

    matched_location = next(
        (loc for loc in facts.known_locations if loc.lower() in low), None
    )
    if matched_location:
        found["location"] = matched_location
    else:
        # Remember what they *tried* to say, so an unrecognised shelf can be
        # named back to them instead of silently repeating the question.
        guess = re.search(r"\b(?:in|at|to|on)\s+([A-Za-z0-9][\w .\-/]{1,30})", raw)
        if guess:
            found["_location_guess"] = guess.group(1).strip().rstrip(" .")
        elif 0 < len(raw.strip()) <= 30 and not re.fullmatch(r"[\d\s]+", raw.strip()):
            found["_location_guess"] = raw.strip()

    for cat in facts.categories:
        if cat["name"].lower() in low:
            found["category_name"] = cat["name"]
            found["category_id"] = cat["id"]
            break

    for kind, amount in _MONEY_RE.findall(raw):
        key = "cost_price" if kind.lower() in ("cost", "buy", "purchase") else "selling_price"
        found.setdefault(key, float(amount))

    for u in _UNIT_WORDS:
        if re.search(rf"\b{u}e?s?\b", low):
            found["unit"] = u
            break

    bc = re.search(r"\b(\d{8,14})\b", low)
    if bc:
        found["barcode"] = bc.group(1)

    return found


def _vet_new_product(args: Dict[str, Any], facts: InventoryFacts) -> Tuple[str, bool]:
    """Check a proposed product against the company's own vocabulary.

    Returns (message, ready_to_preview). Missing or unrecognised values produce
    a question rather than a guess: a made-up shelf or category creates a
    product that the app's own filters cannot find afterwards.
    """
    name = str(args.get("name", "")).strip()
    if not name:
        return "What should the product be called?", False

    # Guard against creating a second copy of something that exists.
    existing = _resolver(facts).resolve(name, limit=3)
    if existing.status in ("resolved", "ambiguous"):
        close = existing.candidates[0]
        if close.score >= 0.9:
            return (
                f"**{close.name}** (`{close.barcode}`) is already in your catalog with "
                f"{getattr(close.product, 'quantity', 0)} units. Did you want to add stock "
                f"to it instead? If this really is a different product, give me a "
                f"barcode or a more specific name.",
                False,
            )

    try:
        qty = int(args.get("quantity"))
    except (TypeError, ValueError):
        return f"How many units of **{name}** are you starting with?", False
    if qty < 0:
        return "Opening stock can't be negative.", False

    known = facts.known_locations
    location = str(args.get("location", "")).strip()
    if not location:
        rejected = str(args.pop("_location_guess", "")).strip()
        if rejected and known:
            listed = ", ".join(f"**{loc}**" for loc in known[:12])
            more = f" (+{len(known) - 12} more)" if len(known) > 12 else ""
            return (
                f"I don't have a location called \"{rejected}\". "
                f"Your locations are: {listed}{more}. Which one should it go to?",
                False,
            )
        if known:
            listed = ", ".join(f"**{loc}**" for loc in known[:12])
            more = f" (+{len(known) - 12} more)" if len(known) > 12 else ""
            return (
                f"Where should the {qty} units of **{name}** be stored? "
                f"Your locations are: {listed}{more}.",
                False,
            )
        return f"Where should the {qty} units of **{name}** be stored?", False

    if known:
        match = next((l for l in known if l.lower() == location.lower()), None)
        if match is None:
            listed = ", ".join(f"**{loc}**" for loc in known[:12])
            return (
                f"I don't recognise the location \"{location}\". "
                f"Your locations are: {listed}. Which should it go to?",
                False,
            )
        args["location"] = match

    # Snap the category to one that already exists so the app's filters work.
    wanted = str(args.get("category_name", "")).strip()
    if wanted and facts.categories:
        cat = facts.category_by_name(wanted)
        if cat is None:
            names = ", ".join(f"**{c['name']}**" for c in facts.categories[:12])
            return (
                f"There's no **{wanted}** category. Your categories are: {names}. "
                f"Which one fits, or shall I leave it uncategorised?",
                False,
            )
        args["category_name"] = cat["name"]
        args["category_id"] = cat["id"]

    args.pop("_location_guess", None)
    return _build_new_product_preview(args, facts), True


# ---------------------------------------------------------------------------
# Bulk (multi-product) requests
# ---------------------------------------------------------------------------

def _bulk_from_tool_args(args: Dict[str, Any], facts: InventoryFacts):
    """Turn a `bulk_action` tool call into a resolved plan, or None."""
    operation = str(args.get("operation", "")).strip().lower()
    mapped = BULK_OPERATIONS.get(operation)
    if mapped is None:
        return None
    tool, mode = mapped

    selector = bulk.selector_for_key(str(args.get("selector", "")), facts)
    if selector is None:
        return None

    try:
        qty = int(args.get("qty") or 0)
    except (TypeError, ValueError):
        qty = 0

    if tool == "update_stock" and mode == "fixed":
        if qty <= 0:
            return None
        delta = -qty if operation == "deduct_stock" else qty
        call_args: Dict[str, Any] = {
            "qty_change": delta,
            "reason": "Bulk adjustment via Ask AI",
        }
    elif tool == "update_stock":
        call_args = {"reason": "Bulk top-up to threshold via Ask AI"}
    elif tool == "create_purchase_order":
        if qty > 0:
            mode = "fixed"
            call_args = {"reorder_qty": qty, "supplier_name": ""}
        else:
            call_args = {"supplier_name": ""}
    elif tool == "set_reorder_threshold":
        if qty <= 0:
            return None
        call_args = {"new_threshold": qty}
    else:  # audit_inventory
        call_args = {"actual_stock": max(0, qty), "notes": "Bulk audit via Ask AI"}

    return bulk.build(tool, selector, facts, call_args, mode)


def _bulk_response(
    plan,
    facts: InventoryFacts,
    state: GraphState,
    company_id: str,
    session_id: str,
) -> GraphState:
    """Preview a bulk plan, or explain that nothing qualifies.

    An empty selection is a real answer. Letting it fall through to the model
    is how "add 10 to everything low" ended up creating a product called
    *pieces* when nothing was low.
    """
    if not may_run_tool(plan.tool, state.get("permissions")):
        pending_actions.clear(company_id, session_id)
        return _deny_write_preview(plan.tool, state)
    if not plan.targets:
        pending_actions.clear(company_id, session_id)
        state["generation"] = bulk.empty_message(plan, facts)
        state["pending_action"] = None
        state["response_kind"] = "prose"
        state["executed_actions"] = []
        state["answered_by"] = "deterministic"
        state["llm_calls"] = 0
        return state

    action = plan.to_action()
    stamped = _arm_pending(company_id, session_id, action)
    state["pending_action"] = stamped
    state["generation"] = bulk.preview(plan, facts)
    state["response_kind"] = "bulk_preview"
    state["items"] = action["targets"]
    state["executed_actions"] = []
    state["answered_by"] = "deterministic"
    state["llm_calls"] = 0
    return state


def _guardrail_check(tool: str, product: ProductFact, args: Dict[str, Any]):
    guardrails = InventoryGuardrails()
    if tool == "update_stock":
        new_stock = product.quantity + int(args.get("qty_change", 0))
        return guardrails.validate_action(
            "update_stock",
            {"new_stock": new_stock},
            {"stock": product.quantity, "cost_price": product.cost_price},
        )
    if tool == "create_purchase_order":
        return guardrails.validate_action(
            "create_reorder_po",
            {"quantity": int(args.get("reorder_qty", 0)), "cost_price": product.cost_price},
            {"stock": product.quantity, "cost_price": product.cost_price},
        )
    return None


def _apply_single(
    tool: str, product: ProductFact, args: Dict[str, Any], company_id: str
) -> Dict[str, Any]:
    """Perform one write. Shared by the single-product path and by bulk."""
    if tool == "update_stock":
        return writes.update_stock(
            product,
            int(args["qty_change"]),
            args.get("reason", "AI adjustment"),
            company_id,
            location=args.get("location") or None,
        )
    if tool == "create_purchase_order":
        return writes.create_purchase_order(
            product, int(args["reorder_qty"]), args.get("supplier_name", ""), company_id
        )
    if tool == "transfer_stock":
        return writes.transfer_stock(
            product, args["from_location"], args["to_location"], int(args["qty"]), company_id
        )
    if tool == "audit_inventory":
        return writes.audit_inventory(
            product, int(args["actual_stock"]), args.get("notes", "Physical audit"), company_id
        )
    if tool == "set_reorder_threshold":
        return writes.set_min_threshold(product, int(args["new_threshold"]), company_id)
    return {"success": False, "error": f"unknown action {tool}"}


def _execute_pending(
    action: Dict[str, Any],
    facts: InventoryFacts,
    company_id: str,
    permissions=None,
) -> Tuple[str, Dict[str, Any]]:
    """Run a previously previewed action against fresh facts.

    The permission check lives here rather than at preview time because this is
    the single choke point every chat-driven write passes through — a refusal
    here cannot be routed around by a differently-worded request.
    """
    tool = action["tool"]
    args = action["args"]

    # A bulk action is many writes of one kind; it is checked, and reported,
    # against that kind.
    checked_tool = action.get("inner_tool", tool) if tool == BULK_SENTINEL else tool

    if not may_run_tool(checked_tool, permissions):
        needed = permission_for_tool(checked_tool)
        return (
            "You don't have permission to make that change, so I've left "
            f"everything as it was. Ask an admin for the **{needed}** "
            "permission if you need it.",
            {
                "tool": tool,
                "result": {"success": False, "error": "permission_denied"},
            },
        )

    if tool == BULK_SENTINEL:
        return bulk.execute(
            action,
            facts,
            company_id,
            lambda inner, product, call_args: _apply_single(
                inner, product, call_args, company_id
            ),
        )

    if tool == "create_product":
        result = writes.create_product(company_id=company_id, **args)
        if not result.get("success"):
            return (
                f"I couldn't create that product: {result.get('error', 'unknown error')}.",
                {"tool": tool, "result": result},
            )
        where = f" at {result['location']}" if result.get("location") else ""
        return (
            f"Added **{result['product_name']}** to your catalog with "
            f"**{result['quantity']} units**{where}.",
            {"tool": tool, "result": result},
        )

    product = facts.lookup(action["barcode"]) or facts.by_id(action.get("product_id", ""))
    if product is None:
        return (
            f"**{action.get('product_name', 'That product')}** is no longer in your "
            f"catalog, so I didn't apply the change.",
            {"tool": tool, "result": {"success": False, "error": "product not found"}},
        )

    result = _apply_single(tool, product, args, company_id)

    if not result.get("success"):
        return (
            f"I couldn't apply that change: {result.get('error', 'unknown error')}.",
            {"tool": tool, "result": result},
        )

    if tool == "update_stock":
        delta = int(result["qty_change"])
        message = persona.done(
            "in" if delta >= 0 else "out", product.name, abs(delta), result["new_stock"], language.is_hinglish("")
        ) + f"\n\n_{result['old_stock']} → {result['new_stock']} units ({delta:+d})_"
    elif tool == "create_purchase_order":
        message = persona.done(
            "order", product.name, result["reorder_qty"], None, language.is_hinglish("")
        ) + f"\n\n_{result['po_id']} · {result['supplier']} · {money.money(result['total_cost'])}_"
    elif tool == "transfer_stock":
        message = (
            f"Ho gaya! **{result['qty']} {product.name}** {result['from_location']} se {result['to_location']} bhej diye."
            if language.is_hinglish("")
            else f"Moved **{result['qty']} units** of **{product.name}** from "
            f"{result['from_location']} to {result['to_location']}."
        )
    elif tool == "audit_inventory":
        message = (
            f"Likh liya! **{product.name}** ab **{result['actual_stock']}** hai."
            if language.is_hinglish("")
            else f"Audit recorded for **{product.name}**: set to "
            f"**{result['actual_stock']} units** ({result['discrepancy']:+d} vs system)."
        )
    else:
        message = (
            f"Ho gaya! **{product.name}** ab **{result['new_threshold']}** se kam hote hi bata doongi."
            if language.is_hinglish("")
            else f"Reorder threshold for **{product.name}** is now "
            f"**{result['new_threshold']}** (was {result['old_threshold']})."
        )

    return message, {"tool": tool, "result": result}


def _propose(
    state: GraphState,
    draft: "actions.Draft",
    facts: InventoryFacts,
    company_id: str,
    session_id: str,
) -> GraphState:
    """Ask for what is missing, say why not, or put up the card."""
    state["executed_actions"] = []
    state["answered_by"] = "deterministic"
    state["llm_calls"] = 0
    state["pending_action"] = None
    # Retrieval offers look-alike products for a stock change. This is settled.
    state["clarification_options"] = None
    pending_actions.clear(company_id, session_id)
    if not actions.allowed(draft.action.permission, state.get("permissions")):
        state["generation"] = (
            f"You don't have permission to {draft.action.does}. An admin can turn it on for you "
            "under Settings, Team."
        )
        state["response_kind"] = "prose"
        return state

    outcome = actions.settle(draft, facts)
    if isinstance(outcome, actions.Refuse):
        state["generation"] = outcome.text
        state["response_kind"] = "prose"
    elif isinstance(outcome, actions.Ask):
        pending_actions.put(company_id, session_id, draft.to_pending())
        state["generation"] = persona.action_ask(
            draft.action.name, outcome.slot, draft.slots, outcome.text, language.is_hinglish(state.get("original_question"))
        )
        state["clarification_options"] = outcome.options or None
        state["response_kind"] = "clarification"
    else:
        state["pending_action"] = pending_actions.put(company_id, session_id, actions.card(draft, outcome))
        said = persona.card(
            draft.action.name, outcome.args, outcome.title, language.is_hinglish(state.get("original_question"))
        )
        state["generation"] = _spoken_card(outcome, said)
        state["response_kind"] = "preview"
    return state


def _spoken_card(card: "actions.Propose", said: str) -> str:
    """The card in words, for the voice assistant and for copying."""
    lines = [said, "", f"**{card.title}**"]
    lines += [f"- {label}: {value}" for label, value in card.fields]
    lines += [f"- {t['name']}: {t['before']} → {t['after']}" for t in card.targets[:10]]
    if len(card.targets) > 10:
        lines.append(f"- and {len(card.targets) - 10} more")
    if card.warning:
        lines.append(f"\n> {card.warning}")
    return "\n".join(lines)


MAX_TRIES = 2


def _ask_change(
    state: GraphState, change: "stock_talk.Change", facts: InventoryFacts, company_id: str, session_id: str
) -> GraphState:
    """Ask for the one thing a change still needs, with something to tap."""
    hinglish = language.is_hinglish(state.get("original_question"))
    missing, item = change.missing, change.open_item
    named = [p for p in (facts.by_id(pid) for pid in (item.products if item else [])) if p is not None]
    options: List[Dict[str, Any]] = []

    def as_option(p: ProductFact) -> Dict[str, Any]:
        return {"name": p.name, "barcode": p.barcode, "stock": p.quantity}

    if missing == "which":
        options = [as_option(p) for p in named[: stock_talk.MAX_OPTIONS]]
        ear = hearing.ear_for(facts)
        shared = [w for w in ear.name_words.get(named[0].id, []) if all(w in ear.name_words.get(p.id, []) for p in named)]
        text = persona.ask_which(" ".join(w.capitalize() for w in shared[:2]) or "product", hinglish)
    elif missing == "quantity":
        product = named[0]
        text = persona.ask_quantity(product.name, change.op, hinglish)
        amounts = [10, 20, 50]
        if change.op == stock_talk.ORDER and product.suggested_reorder_qty > 0:
            amounts = [product.suggested_reorder_qty] + [n for n in amounts if n != product.suggested_reorder_qty]
        options = [{"name": str(n)} for n in amounts[:3]]
    elif missing == "op":
        first = facts.by_id(change.items[0].products[0])
        text = persona.ask_operation(first.name if first else "", hinglish)
        options = [{"name": n} for n in (("Add karo", "Kam karo", "Order karo") if hinglish else ("Add", "Remove", "Order"))]
    else:
        text = (
            persona.not_found(change.unknown, hinglish)
            if change.unknown
            else persona.ask_product(change.op, item.quantity if item else None, hinglish)
        )
        likely = facts.needs_reorder if change.op == stock_talk.ORDER else sorted(
            facts.products, key=lambda p: -p.units_out_window
        )
        options = [as_option(p) for p in likely[:4]]
    if change.tries and (not change.unknown or missing != "product"):
        text = persona.try_again(hinglish)

    pending_actions.put(
        company_id, session_id, {"tool": stock_talk.TOOL, "change": change.to_dict(), "options": options}
    )
    state["generation"] = text
    state["clarification_options"] = options or None
    state["pending_action"] = None
    state["response_kind"] = "clarification"
    state["executed_actions"] = []
    state["answered_by"] = "deterministic"
    state["llm_calls"] = 0
    return state


async def _carry_change(
    state: GraphState, change: "stock_talk.Change", facts: InventoryFacts, company_id: str, session_id: str
) -> GraphState:
    """Take a spoken change as far as it goes: a question, or a card to say yes to."""
    tool = stock_talk.TOOLS.get(change.op)
    if tool and not may_run_tool(tool, state.get("permissions")):
        pending_actions.clear(company_id, session_id)
        return _deny_write_preview(tool, state)
    if change.missing:
        if change.tries > MAX_TRIES:
            # Asking a third time is nagging. Let go, and leave the door open.
            pending_actions.clear(company_id, session_id)
            state["generation"] = persona.dropped(language.is_hinglish(state.get("original_question")))
            state["executed_actions"] = []
            state["answered_by"] = "deterministic"
            state["response_kind"] = "prose"
            return state
        await _trace(state, "Need one more thing", detail=change.missing, kind="preview")
        return _ask_change(state, change, facts, company_id, session_id)

    amounts: Dict[str, int] = {}
    for item in change.items:
        amounts[item.products[0]] = amounts.get(item.products[0], 0) + int(item.quantity or 0)
    if change.op == stock_talk.OUT:
        amounts = {pid: -n for pid, n in amounts.items()}
    products = [p for p in (facts.by_id(pid) for pid in amounts) if p is not None]
    await _trace(
        state, "Worked out the change", detail=", ".join(f"{p.name} {amounts[p.id]:+d}" for p in products[:3]),
        kind="preview",
    )
    if len(products) == 1:
        n = amounts[products[0].id]
        args: Dict[str, Any] = (
            {"reorder_qty": n, "supplier_name": ""}
            if tool == "create_purchase_order"
            else {"qty_change": n, "reason": "AI adjustment"}
        )
        if change.location and tool == "update_stock":
            args["location"] = change.location
        return _preview_write(state, tool, products[0], args, change.said, company_id, session_id)
    args = {"supplier_name": ""} if tool == "create_purchase_order" else {"reason": "AI adjustment"}
    if change.location and tool == "update_stock":
        args["location"] = change.location
    plan = bulk.BulkPlan(tool, "each", "products", products, args=args, mode="each", amounts=amounts)
    return _bulk_response(plan, facts, state, company_id, session_id)


async def execution_agent_node(state: GraphState) -> GraphState:
    question = state.get("question", "")
    company_id = state.get("company_id", "default")
    session_id = state.get("session_id", "default")
    facts: InventoryFacts = state["facts"]
    executed: List[Dict[str, Any]] = []

    blocked = _pronoun_reply(state)
    if blocked is not None:
        return blocked

    # --- 1. Resolve an outstanding confirmation without touching a model ---
    pending = pending_actions.get(company_id, session_id)

    # The user is answering "which one did you mean?". Their reply is a barcode
    # or a name and carries no quantity, so the action has to be recovered from
    # the request that triggered the question — otherwise picking a product
    # just prints its details and the original intent is quietly dropped.
    # Collecting the fields for a new product takes several turns. The draft is
    # kept so each answer adds to it, instead of every reply being read as a
    # fresh, contextless request.
    if state.get("declined"):
        state["generation"] = persona.another_time(language.is_hinglish(state.get("original_question")))
        state["executed_actions"] = []
        state["answered_by"] = "deterministic"
        state["response_kind"] = "prose"
        return state

    if state.get("change") is not None:
        return await _carry_change(state, state["change"], facts, company_id, session_id)
    if pending and pending.get("tool") == stock_talk.TOOL:
        # A bare yes or no while Nova is still asking how many.
        hinglish = language.is_hinglish(state.get("original_question"))
        if is_cancellation(question):
            pending_actions.clear(company_id, session_id)
            state["generation"] = persona.dropped(hinglish)
            state["executed_actions"] = []
            state["response_kind"] = "prose"
            state["answered_by"] = "pending"
            return state
        return _ask_change(
            state, stock_talk.Change.from_dict(pending.get("change") or {}), facts, company_id, session_id
        )

    if state.get("action") is not None:
        await _trace(state, "Worked out what will change", detail=state["action"].action.confirm, kind="preview")
        return _propose(state, state["action"], facts, company_id, session_id)

    if pending and pending.get("runs") == "app" and is_confirmation(question):
        # The app carries these out when its own button is pressed.
        state["generation"] = "Tap **" + str(pending.get("confirm_label") or "Confirm") + "** on the card to go ahead."
        state["pending_action"] = pending
        state["executed_actions"] = []
        state["answered_by"] = "pending"
        state["response_kind"] = "preview"
        return state

    draft_open = bool(pending and pending.get("tool") == "__new_product__")
    if draft_open and is_cancellation(question):
        pending_actions.clear(company_id, session_id)
        state["generation"] = "Cancelled — no product was created."
        state["executed_actions"] = []
        state["response_kind"] = "prose"
        state["answered_by"] = "pending"
        return state

    # --- 1b. A request about a *group* of products, before anything reads the
    # sentence as one product's name ---
    #
    # "add 10 pieces to all low stock items" names no product at all. The
    # resolver used to reduce it to the token "low", match nothing, and the
    # model then reached for create_product — which asked for a location and
    # created a product called "pieces". A selector is resolved from the
    # snapshot here instead, and the user confirms the full list.
    if not (pending and pending.get("tool") in ("__clarify__", LOCATION_QUESTION, actions.QUESTION)):
        plan = bulk.parse(question, facts)
        if plan is not None:
            if draft_open:
                # The user has moved on from the half-finished product.
                pending_actions.clear(company_id, session_id)
            return _bulk_response(plan, facts, state, company_id, session_id)

    if draft_open or _NEW_PRODUCT_RE.search(question):
        if not may_run_tool("create_product", state.get("permissions")):
            if draft_open:
                pending_actions.clear(company_id, session_id)
            return _deny_write_preview("create_product", state)
        draft = dict((pending or {}).get("draft") or {})
        draft.update(
            _extract_product_fields(question, facts, have_name=bool(draft.get("name")))
        )
        message, ready = _vet_new_product(draft, facts)
        if ready:
            pending_actions.clear(company_id, session_id)
            action = {
                "tool": "create_product",
                "args": draft,
                "barcode": draft.get("barcode", ""),
                "product_id": "",
                "product_name": draft.get("name", ""),
            }
            stamped = _arm_pending(company_id, session_id, action)
            state["pending_action"] = stamped
            state["response_kind"] = "preview"
        else:
            pending_actions.put(
                company_id, session_id, {"tool": "__new_product__", "draft": draft}
            )
            state["response_kind"] = "clarification"
        state["generation"] = message
        state["executed_actions"] = []
        state["answered_by"] = "deterministic"
        state["llm_calls"] = 0
        return state

    if pending and pending.get("tool") == LOCATION_QUESTION and not is_cancellation(question):
        location = _named_location(question, pending)
        product = facts.lookup(pending.get("barcode") or "") or facts.by_id(
            pending.get("product_id") or ""
        )
        if location is None or product is None:
            return _ask_location(state, pending)
        tool = pending["action_tool"]
        if not may_run_tool(tool, state.get("permissions")):
            return _deny_write_preview(tool, state)
        await _trace(state, "Got the location", detail=f"{product.name} · {location}", kind="link")
        return _preview_write(
            state, tool, product, {**pending["args"], "location": location},
            question, company_id, session_id,
        )

    if pending and pending.get("tool") == "__clarify__":
        if is_cancellation(question):
            pending_actions.clear(company_id, session_id)
            state["generation"] = persona.dropped(language.is_hinglish(state.get("original_question")))
            state["executed_actions"] = []
            state["response_kind"] = "prose"
            state["answered_by"] = "pending"
            return state

        chosen = _resolver(facts).resolve(question, limit=5)
        intent = _stock_intent(pending.get("original_question", ""))
        if chosen.status == "resolved" and intent:
            pending_actions.clear(company_id, session_id)
            tool, args = intent
            if not may_run_tool(tool, state.get("permissions")):
                return _deny_write_preview(tool, state)
            return _preview_write(
                state, tool, chosen.product, args,
                pending.get("original_question", ""), company_id, session_id,
            )
        pending = None  # not an answer to the question; treat normally

    if pending:
        if is_cancellation(question):
            pending_actions.clear(company_id, session_id)
            state["generation"] = persona.dropped(language.is_hinglish(state.get("original_question")))
            state["executed_actions"] = []
            state["answered_by"] = "pending"
            state["response_kind"] = "prose"
            return state
        edited = _edit_pending_preview(
            pending, question, facts, state, company_id, session_id
        )
        if edited is not None:
            return edited
        if is_confirmation(question):
            wanted = (state.get("confirm_action_id") or "").strip()
            live_id = str(pending.get("action_id") or "")
            if wanted and live_id and wanted != live_id:
                state["generation"] = (
                    "That confirmation is for an earlier preview, so I left "
                    "inventory unchanged. Confirm the latest card if you still "
                    "want the change."
                )
                state["pending_action"] = pending
                state["executed_actions"] = []
                state["answered_by"] = "pending"
                state["response_kind"] = "preview"
                return state
            pop_status, claimed = await asyncio.to_thread(
                pending_actions.pop_if_match, company_id, session_id, wanted or None
            )
            if pop_status == "mismatch":
                state["generation"] = (
                    "That confirmation is for an earlier preview, so I left "
                    "inventory unchanged. Confirm the latest card if you still "
                    "want the change."
                )
                state["pending_action"] = claimed
                state["executed_actions"] = []
                state["answered_by"] = "pending"
                state["response_kind"] = "preview"
                return state
            if pop_status != "claimed" or not claimed:
                state["generation"] = (
                    "That action was already handled or has expired. "
                    "Ask again if you still want to make the change."
                )
                state["executed_actions"] = []
                state["answered_by"] = "pending"
                state["response_kind"] = "prose"
                return state
            fresh = await asyncio.to_thread(fact_store.get, company_id, True)
            state["facts"] = fresh
            message, record = await asyncio.to_thread(
                _execute_pending,
                claimed,
                fresh,
                company_id,
                state.get("permissions"),
            )
            await _trace(
                state,
                "Executed confirmed write",
                detail=str(claimed.get("tool") or "").replace("_", " "),
                kind="execute",
            )
            state["generation"] = message
            state["executed_actions"] = [record]
            state["answered_by"] = "pending"
            state["response_kind"] = "executed"
            return state

    # --- 2. Settle product identity before the model gets a say ---
    #
    # Catalogs legitimately contain several products with the same name, told
    # apart only by barcode. Left to itself the model improvises here: it writes
    # its own "which one did you mean?" prose (so the client gets no tappable
    # options and the user has to retype), and it has been observed replying
    # "not found" for a barcode it had just listed. The resolver already knows
    # the answer, so it decides — deterministically, for free, and in a shape
    # the UI can render.
    ambiguous = state.get("clarification_options")
    if ambiguous:
        resolution = _resolver(facts).resolve(question, limit=5)
        if resolution.status == "ambiguous":
            if _stock_intent(question):
                pending_actions.put(
                    company_id,
                    session_id,
                    {"tool": "__clarify__", "original_question": question},
                )
            state["generation"] = resolution.clarification()
            state["clarification_options"] = resolution.options()
            state["response_kind"] = "clarification"
            state["executed_actions"] = []
            state["answered_by"] = "deterministic"
            state["llm_calls"] = 0
            return state
        # The resolver settled it after all; drop the stale hint.
        state["clarification_options"] = None

    # --- 2b. An unambiguous stock change is a parse, not a reasoning problem ---
    previewed = _preview_settled_write(
        question, facts, state, company_id, session_id
    )
    if previewed is not None:
        return previewed

    # --- 3. Ask the model which action to take ---
    client = llm_factory.get_llm(
        llm_factory.AGENT,
        temperature=0.0,
        tools=EXECUTION_TOOLS + ([do_in_app] if state.get("client_actions") else []),
    )
    if client is None:
        state["generation"] = (
            "Yeh mujhe pakka samajh nahi aaya, isliye kuch badla nahi. Aise boliye: *20 maggi add karo*."
            if language.is_hinglish(state.get("original_question"))
            else "I can't reach the reasoning model right now, so I won't guess at a "
            "stock change. Try again shortly, or make the change directly in the app."
        )
        state["executed_actions"] = []
        state["answered_by"] = "fallback"
        return state

    system = (
        f"You are the inventory execution agent for {business_context(state.get('business_type', 'retail_store'))}.\n\n"
        f"{state.get('context_block', '')}\n\n"
        "RULES:\n"
        "1. Use the exact product names and barcodes shown above. Never invent one.\n"
        "2. If the request is ambiguous between products, call search_products and "
        "then ask the user which they meant. Do not pick one yourself.\n"
        "3. If a quantity is missing, ask for it. Do not assume a number.\n"
        "4. Write actions are previewed for the user to confirm, so call the write "
        "tool once you know the product and quantity.\n"
        "5. Stock levels are already given above — do not call tools to re-read "
        "what you can see.\n"
        "6. To add a product that does not exist yet, call create_product. "
        "Search first — if something close already exists, adjust its stock "
        "instead of creating a duplicate.\n"
        "7. Never invent a location, category, price or barcode. Omit what you "
        "were not told and it will be asked for; a plausible-looking guess is "
        "worse than a question because it silently corrupts stock valuation.\n"
        "8. When a product holds stock in more than one location, pass the "
        "location on update_stock.\n"
        "9. Be brief and concrete. Lead with the direct answer.\n"
        + persona.VOICE
    )

    messages: List[Any] = [SystemMessage(content=system)]
    messages.extend(sanitize_history(state.get("history")))
    messages.append(HumanMessage(content=question + _as_heard(state)))

    generation = ""
    llm_calls = 0
    answered_by = "llm"

    for _ in range(MAX_TOOL_ITERATIONS):
        try:
            response = await stream_message(client, messages, llm_factory.AGENT)
            llm_calls += 1
        except Exception as exc:
            print(f"[execution] LLM call failed: {exc}")
            generation = (
                "I couldn't complete that action — the model call failed. "
                "Nothing was changed."
            )
            answered_by = "fallback"
            break

        messages.append(response)
        tool_calls = getattr(response, "tool_calls", None) or []

        if not tool_calls:
            generation = _text(response)
            break

        wrote_preview = False
        for call in tool_calls:
            name = call.get("name", "")
            args = call.get("args", {}) or {}
            call_id = call.get("id", "")

            if name == "do_in_app" and state.get("client_actions"):
                draft = actions.from_model(str(args.get("action")), str(args.get("said")), facts)
                if draft is None:
                    messages.append(
                        ToolMessage(
                            content=_json({"error": "not understood; ask the user for the missing detail"}),
                            tool_call_id=call_id,
                        )
                    )
                    continue
                _propose(state, draft, facts, company_id, session_id)
                state["answered_by"] = "llm"
                state["llm_calls"] = llm_calls
                return state

            if name not in WRITE_TOOL_NAMES:
                result = run_read_tool(
                    name, args, facts, include_invoices=can_view_invoices(state.get("permissions"))
                )
                await _trace(
                    state,
                    f"Called {name.replace('_', ' ')}",
                    detail=", ".join(f"{k}={v}" for k, v in list(args.items())[:2]) or None,
                    kind="tool",
                )
                messages.append(ToolMessage(content=_json(result), tool_call_id=call_id))
                continue

            if name == "bulk_action":
                plan = _bulk_from_tool_args(args, facts)
                if plan is None:
                    messages.append(
                        ToolMessage(
                            content=_json({
                                "error": "unusable bulk request",
                                "valid_operations": sorted(BULK_OPERATIONS),
                                "valid_selectors": [s.key for s in bulk.SELECTORS]
                                + ["category:<name>", "location:<name>"],
                                "hint": "A quantity is required for add_stock, "
                                        "deduct_stock, set_threshold and audit.",
                            }),
                            tool_call_id=call_id,
                        )
                    )
                    continue
                _bulk_response(plan, facts, state, company_id, session_id)
                generation = state["generation"]
                # The answer is computed, but a model call got us here — say so,
                # or the telemetry hides a request the parser should have caught.
                answered_by = "llm"
                wrote_preview = True
                break

            if not may_run_tool(name, state.get("permissions")):
                _deny_write_preview(name, state)
                generation = state["generation"]
                answered_by = "deterministic"
                wrote_preview = True
                break

            # Creating a product has no existing SKU to resolve; it is checked
            # for completeness and for accidentally duplicating one instead.
            if name == "create_product":
                # A request naming a group of products is never a request to
                # create one. Without this the model answers "add 10 to every
                # low stock item" by inventing a product.
                selector = bulk.find_selector(question, facts)
                if selector is not None:
                    matched = selector.pick(facts)
                    generation = (
                        f"That's about **{len(matched)} {selector.label}**, not a new "
                        "product, so I haven't created anything. Tell me what to do to "
                        "them — for example *add 10 units to each*, *top them up to "
                        "their minimum*, or *order what each one needs*."
                        if matched
                        else bulk.selector_for_key(selector.key, facts).empty_message
                    )
                    state["response_kind"] = "clarification"
                    wrote_preview = True
                    break
                draft = {k: v for k, v in args.items() if v not in ("", None)}
                args = draft
                generation, ready = _vet_new_product(args, facts)
                if not ready:
                    pending_actions.put(
                        company_id, session_id,
                        {"tool": "__new_product__", "draft": args},
                    )
                if ready:
                    action = {"tool": name, "args": args, "barcode": args.get("barcode", ""),
                              "product_id": "", "product_name": args.get("name", "")}
                    stamped = _arm_pending(company_id, session_id, action)
                    state["pending_action"] = stamped
                    state["response_kind"] = "preview"
                else:
                    state["response_kind"] = "clarification"
                wrote_preview = True
                break

            resolution = _resolver(facts).resolve(str(args.get("product", "")))
            if resolution.status == "ambiguous":
                generation = resolution.clarification()
                state["clarification_options"] = resolution.options()
                state["response_kind"] = "clarification"
                wrote_preview = True
                break
            if resolution.status == "not_found":
                generation = resolution.clarification()
                wrote_preview = True
                break

            product = resolution.product
            # Before the guardrails, so their limits see the real piece count.
            args = _in_base_units(name, product, args, question)
            verdict = _guardrail_check(name, product, args)
            if verdict is not None and not verdict.passed:
                generation = (
                    "I stopped that action: " + " ".join(verdict.reasons)
                )
                wrote_preview = True
                break

            action = {
                "tool": name,
                "args": args,
                "barcode": product.barcode,
                "product_id": product.id,
                "product_name": product.name,
            }
            stamped = _arm_pending(company_id, session_id, action, product)
            state["response_kind"] = "preview"
            generation = _build_preview(name, product, args)
            if verdict is not None and verdict.requires_human_approval and verdict.reasons:
                generation += "\n\n> Note: " + " ".join(verdict.reasons)
            state["pending_action"] = stamped
            await _trace(
                state,
                "Prepared confirmation preview",
                detail=f"{name.replace('_', ' ')} · {product.name}",
                kind="preview",
            )
            wrote_preview = True
            break

        if wrote_preview:
            break

    if not generation:
        generation = (
            "I couldn't work out which product and quantity you meant. "
            "Try something like *Add 50 units of <product name>*."
        )
        answered_by = "fallback"

    state["generation"] = generation
    state["executed_actions"] = executed
    state["llm_calls"] = llm_calls
    state["answered_by"] = answered_by
    return state


def _real_data_answer(
    question: str, facts: InventoryFacts, company_id: str, state: GraphState
) -> str:
    """The closest answer that is built from the catalog rather than written.

    Used when a model answer has to be thrown away. Deterministic coverage is
    tried first so the user still gets what they asked for; the health summary
    is the floor, and it is always real.
    """
    try:
        instant = deterministic.answer(
            question,
            facts,
            company_id,
            state.get("business_type", "retail_store"),
            history=state.get("history"),
            memory=state.get("memory"),
            can_view_invoices=can_view_invoices(state.get("permissions")),
        )
        if instant:
            return instant.text
    except Exception as exc:
        print(f"[fallback] deterministic answer failed: {exc}")
    try:
        # No apology, and no mention of the discarded draft. Explaining the
        # machinery to the user reads as the assistant admitting it is broken,
        # in the middle of an answer that is actually correct.
        return conversation.fallback(question, facts, state.get("history"))
    except Exception:
        return ""


def _fact_check(
    answer: str,
    facts: InventoryFacts,
    where: str,
    fallback: Optional[Any] = None,
) -> str:
    """Correct claims the snapshot contradicts before the answer is sent.

    Quantities are repaired in place. Invented product names are not repairable
    — an answer listing "SKU 1, SKU 2" has no relationship to the catalog at
    all — so the whole answer is replaced with one built from real data.
    """
    try:
        corrected, issues = verify.check_answer(answer, facts)
    except Exception as exc:
        print(f"[{where}] fact check skipped: {exc}")
        return answer
    if issues:
        print(f"[{where}] corrected model output -> {verify.describe(issues)}")

    invented = [i for i in issues if i.kind == "placeholder"]
    if invented and fallback is not None:
        replacement = fallback()
        if replacement:
            print(
                f"[{where}] replaced an answer containing placeholder names: "
                + ", ".join(i.detail for i in invented[:5])
            )
            return replacement
    return corrected


async def _emit(name: str, payload: Dict[str, Any]) -> None:
    """Send something to whoever is streaming this turn; nobody may be."""
    try:
        await adispatch_custom_event(name, payload)
    except Exception:
        # Outside a streamed run (tests, plain /api/chat) there is no listener.
        pass


async def _trace(
    state: GraphState,
    step: str,
    detail: Optional[str] = None,
    kind: str = "step",
    *,
    status: str = "done",
    update: Optional[str] = None,
    ms: Optional[int] = None,
) -> str:
    """Record a step that really happened, and stream it as it does.

    Work that takes time is announced with ``status="active"`` and finished by a
    second call passing the returned id as [update].
    """
    steps = list(state.get("trace_steps") or [])
    entry: Dict[str, Any] = {
        "id": update or f"s{len(steps) + 1}", "step": step, "kind": kind, "status": status,
    }
    if detail:
        entry["detail"] = detail
    if ms is not None:
        entry["ms"] = ms
    if update:
        steps = [entry if s.get("id") == update else s for s in steps]
    else:
        steps.append(entry)
    state["trace_steps"] = steps
    await _emit("nova_step", entry)
    return entry["id"]


def _text(response: Any) -> str:
    """Flatten a LangChain message content into plain text."""
    content = getattr(response, "content", response)
    if isinstance(content, str):
        return content.strip()
    if isinstance(content, list):
        parts = []
        for part in content:
            if isinstance(part, str):
                parts.append(part)
            elif isinstance(part, dict) and part.get("text"):
                parts.append(part["text"])
            elif getattr(part, "text", None):
                parts.append(part.text)
        return "".join(parts).strip()
    return str(content).strip()


# ---------------------------------------------------------------------------
# 4. Answering questions
# ---------------------------------------------------------------------------
#
# Cheapest and most certain first:
#
#   1. the shop graph, when the question has a scope, a join or several parts
#   2. the answer bank, for the everyday reports
#   3. the graph again, for plain questions the bank has no phrase for
#   4. the model, with the same graph as a tool, checked before it is sent

MAX_REFLECTIONS = 1

_TOOL_STEPS = {
    "query_inventory": "Worked it out from your records",
    "search_products": "Searched your products",
    "get_product": "Opened a product",
    "list_products": "Listed products",
    "inventory_summary": "Read the overall numbers",
    "simulate_financial_impact": "Modelled the cash effect",
}

_SHARED_RULES = (
    "- Every product you name and every figure you state must come from the data "
    "above or a tool result. For any total, average, count, ranking or comparison "
    "call query_inventory; never do the arithmetic yourself.\n"
    "- Never write a placeholder like 'SKU 1', 'Product A' or '<product name>'. If "
    "something is missing, say what is missing.\n"
    "- Answer every part of the question, in the order it was asked. If one part "
    "can't be answered from this workspace, say so for that part.\n"
    "- The first sentence is the answer itself, with the product name and number in "
    "it. No preamble, no restating the question, no apologising.\n"
    "- Your reply is read aloud in a busy shop. Use at most two short sentences, about "
    "30 words, then stop. A table may follow for data. No headings, no barcodes in "
    "sentences, no explanation of how you worked it out unless they ask why.\n"
    "- You can only see this workspace: no market trends, competitor prices or web. "
    "If that was asked, say so in one sentence and offer what their own numbers can "
    "tell them instead. Never quietly answer a different question.\n"
    + persona.VOICE
)


def _finish(state: GraphState, facts: InventoryFacts, text: str, **fields: Any) -> GraphState:
    """The fields every finished answer carries."""
    if state.get("intent") == "ANALYTICS":
        state["analytics_data"] = facts.summary(
            include_invoices=can_view_invoices(state.get("permissions"))
        )
    state["generation"] = text
    state["llm_calls"] = fields.pop("llm_calls", 0)
    for key, value in fields.items():
        state[key] = value
    return state


async def _from_graph(
    state: GraphState, facts: InventoryFacts, reasoned: "reasoner.Reasoned"
) -> GraphState:
    for step in reasoned.steps:
        await _trace(state, step.step, detail=step.detail, kind=step.kind)
    part = reasoned.parts[0]
    return _finish(
        state,
        facts,
        reasoned.text,
        answered_by="deterministic",
        response_kind=reasoned.kind,
        items=reasoned.items,
        visual=reasoned.visual,
        sections=reasoned.sections,
        evidence=reasoned.evidence(facts),
        suggestions=part.suggestions or None,
        reasoned=True,
    )


def _reason(
    state: GraphState,
    facts: InventoryFacts,
    *,
    bank_tried: bool = False,
    last_resort: bool = False,
) -> Optional["reasoner.Reasoned"]:
    plan = state.get("plan")
    if plan is None:
        question = state.get("question", "")
        if planner.is_write(question):
            return None
        plan = planner.plan(question, graph_for(facts), state.get("history"))
    try:
        return reasoner.reason(
            plan,
            facts,
            can_view_invoices=can_view_invoices(state.get("permissions")),
            company_id=state.get("company_id", "default"),
            business_type=state.get("business_type", "retail_store"),
            history=state.get("history"),
            memory=state.get("memory"),
            bank_tried=bank_tried,
            last_resort=last_resort,
        )
    except Exception as exc:
        # A gap in the graph must not cost the user the answer the bank or the
        # model would have given.
        print(f"[graph] could not solve {plan.question!r}: {exc!r}")
        return None


async def _answer(state: GraphState, where: str, system: str, temperature: float) -> GraphState:
    question = state.get("question", "")
    company_id = state.get("company_id", "default")
    facts: InventoryFacts = state["facts"]

    blocked = _pronoun_reply(state)
    if blocked is not None:
        return blocked

    allow_invoices = can_view_invoices(state.get("permissions"))
    reasoned = _reason(state, facts)
    if reasoned is not None and not reasoned.unanswered:
        return await _from_graph(state, facts, reasoned)

    # "Low stock but not Dairy", with something in it the planner could not read.
    # The bank would answer "low stock" and never mention the rest.
    plan = state.get("plan")
    narrower = plan is not None and any(q.narrower_than_read for q in plan.queries)
    if reasoned is None and not narrower:
        instant = deterministic.answer(
            question,
            facts,
            company_id,
            state.get("business_type", "retail_store"),
            history=state.get("history"),
            memory=state.get("memory"),
            can_view_invoices=allow_invoices,
        )
        if instant:
            stats_block = deterministic.stats_payload(facts) if instant.include_stats else ""
            await _trace(
                state,
                "Read the answer from live records",
                detail=instant.kind.replace("_", " "),
                kind="instant",
            )
            return _finish(
                state,
                facts,
                instant.text + stats_block,
                answered_by="deterministic",
                clarification_options=instant.clarification_options,
                response_kind=instant.kind,
                items=instant.items,
                visual=instant.visual,
            )
        late = _reason(state, facts, bank_tried=True)
        if late is not None:
            return await _from_graph(state, facts, late)

    client = llm_factory.get_llm(llm_factory.AGENT, temperature=temperature, tools=READ_TOOLS)
    if client is None:
        reasoned = reasoned or _reason(state, facts, bank_tried=True, last_resort=True)
        if reasoned is not None:
            return await _from_graph(state, facts, reasoned)
        await _trace(
            state, "Used what your records show", detail="reasoning model unavailable", kind="fallback"
        )
        return _finish(
            state,
            facts,
            conversation.fallback(question, facts, state.get("history"))
            + _snapshot_block(question, facts),
            answered_by="fallback",
        )
    return await _from_model(state, facts, client, where, system, reasoned)


def _as_heard(state: GraphState) -> str:
    """The recogniser's own words, when they differ from how they were read."""
    heard = state.get("heard")
    if heard is None:
        return ""
    raw = [heard.said] if heard.changed else []
    raw += [a for a in state.get("alternatives") or [] if a and a != heard.said]
    return f"\n\n(Speech recogniser wrote: {' / '.join(raw[:4])})" if raw else ""


def _snapshot_block(question: str, facts: InventoryFacts) -> str:
    return deterministic.stats_payload(facts) if deterministic.wants_snapshot(question) else ""


async def _from_model(
    state: GraphState,
    facts: InventoryFacts,
    client: Any,
    where: str,
    system: str,
    reasoned: Optional["reasoner.Reasoned"],
) -> GraphState:
    """Let the model answer, computing through tools, and judge it before sending."""
    question = state.get("question", "")
    allow_invoices = can_view_invoices(state.get("permissions"))
    grounding = [question, state.get("context_block") or "", system]
    messages: List[Any] = [SystemMessage(content=system)]
    messages.extend(sanitize_history(state.get("history")))
    if reasoned is not None:
        solved = "\n\n".join(f"{p.question}:\n{p.text}" for p in reasoned.parts)
        grounding.append(solved)
        messages.append(
            HumanMessage(
                content=f"{question}\n\nALREADY WORKED OUT, exact, reuse as is:\n{solved}\n\n"
                f"STILL TO ANSWER: {'; '.join(reasoned.unanswered)}"
            )
        )
    else:
        messages.append(HumanMessage(content=question + _as_heard(state)))

    generation = ""
    llm_calls = 0
    reflections = 0
    answered_by = "llm"
    unverified: List[str] = []
    for _ in range(MAX_TOOL_ITERATIONS + MAX_REFLECTIONS):
        label = "Checking the answer again" if reflections else "Thinking it through"
        started = time.perf_counter()
        step_id = await _trace(state, label, kind="think", status="active")
        try:
            response = await stream_message(client, messages, llm_factory.AGENT)
            llm_calls += 1
        except Exception as exc:
            print(f"[{where}] LLM call failed: {exc}")
            await _trace(state, label, detail="the model did not respond", kind="fallback", update=step_id)
            if not generation:
                answered_by = "fallback"
            break
        await _trace(
            state, label, kind="think", update=step_id,
            ms=int((time.perf_counter() - started) * 1000),
        )

        messages.append(response)
        tool_calls = getattr(response, "tool_calls", None) or []
        draft = _text(response)
        if tool_calls:
            if draft:
                # "Let me check…" was streamed; it is not part of the answer.
                await _emit("nova_reset", {})
            for call in tool_calls:
                name = call.get("name", "")
                args = call.get("args", {}) or {}
                result = run_read_tool(name, args, facts, include_invoices=allow_invoices)
                payload = _json(result)
                grounding.append(payload)
                await _trace(
                    state, _TOOL_STEPS.get(name, "Looked it up"), detail=_describe_call(args), kind="tool"
                )
                messages.append(ToolMessage(content=payload, tool_call_id=call.get("id", "")))
            continue

        generation = draft
        missed = reasoner.unaddressed(question, generation, facts)
        unverified = verify.ungrounded_figures(generation, grounding)
        if not generation or not (missed or unverified) or reflections >= MAX_REFLECTIONS:
            break
        reflections += 1
        problems = []
        if missed:
            problems.append(f"it never mentions {', '.join(missed)}, which the question asked about")
        if unverified:
            problems.append(f"these figures are not in the data: {', '.join(unverified)}")
        await _trace(state, "Found a gap and went back", detail="; ".join(problems), kind="verify")
        await _emit("nova_reset", {})
        messages.append(
            HumanMessage(
                content="Before this is sent, fix it: " + "; ".join(problems) + ". Use "
                "query_inventory for any figure, or drop the figure. Reply with the whole "
                "corrected answer and nothing about the correction."
            )
        )

    if not generation:
        reasoned = reasoned or _reason(state, facts, bank_tried=True, last_resort=True)
        if reasoned is not None:
            return await _from_graph(state, facts, reasoned)
        generation = conversation.fallback(question, facts, state.get("history"))
        answered_by = "fallback"

    if answered_by == "llm":
        generation = _fact_check(
            generation,
            facts,
            where,
            fallback=lambda: _real_data_answer(
                question, facts, state.get("company_id", "default"), state
            ),
        )
        if unverified and where == "analytics":
            generation += (
                "\n\n> **Double-check:** I couldn't match "
                f"{', '.join(unverified[:4])} to your records."
            )
        await _trace(
            state,
            "Checked the figures against your records",
            detail=f"{len(unverified)} could not be matched" if unverified else "all matched",
            kind="verify",
        )

    fields: Dict[str, Any] = {}
    if reasoned is not None:
        fields = {"visual": reasoned.visual, "items": reasoned.items, "evidence": reasoned.evidence(facts)}
    return _finish(
        state,
        facts,
        generation + _snapshot_block(question, facts),
        answered_by=answered_by,
        llm_calls=llm_calls,
        **fields,
    )


def _describe_call(args: Dict[str, Any]) -> Optional[str]:
    """Tool arguments as a reader would say them: "low · Dairy · highest"."""
    said = []
    for value in args.values():
        if value in (None, "", 0, [], False):
            continue
        said.append(", ".join(map(str, value)) if isinstance(value, list) else str(value))
    return " · ".join(said[:5]) or None


async def analytics_agent_node(state: GraphState) -> GraphState:
    facts: InventoryFacts = state["facts"]
    system = (
        f"You are the inventory analyst for {business_context(state.get('business_type', 'retail_store'))}.\n\n"
        f"{state.get('context_block', '')}\n\n"
        "RULES:\n"
        + _SHARED_RULES
        + f"- Demand figures come from the last {facts.window_days} days of recorded "
        "stock movements. If a product has no movement, say so rather than implying a "
        "forecast.\n"
        + (
            ""
            if facts.history_is_reliable
            else "- This company is barely recording stock movements. Absence of "
                 "movement means it is NOT BEING TRACKED, not that stock is not "
                 "selling. Never call it dead stock, never total up 'trapped "
                 "capital', and never name it as a business risk. If the question "
                 "needs demand data, say the transaction history is missing and "
                 "recommend recording stock movements.\n"
        )
        + "- Use a markdown table for any list of more than three items, and only for data.\n"
        "- If there is one clear thing to do about it, that is the second sentence."
    )
    return await _answer(state, "analytics", system, temperature=0.1)


async def knowledge_agent_node(state: GraphState) -> GraphState:
    system = (
        f"You are a direct, practical inventory advisor for {business_context(state.get('business_type', 'retail_store'))}.\n\n"
        f"{state.get('context_block', '')}\n\n"
        "RULES:\n"
        + _SHARED_RULES
        + "- Ground advice in the real numbers above and name actual products. If you "
        "need products you haven't been shown, call query_inventory or search_products.\n"
        "- For advice, give the single most useful step first. Add up to three bullets of "
        "under twelve words only if they asked for a plan or a list."
    )
    return await _answer(state, "knowledge", system, temperature=0.2)


# Backwards-compatible aliases used by the existing test scripts.
retrieve = retrieve_node
generate = execution_agent_node
