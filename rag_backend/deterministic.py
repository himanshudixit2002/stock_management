"""
Deterministic answer bank — the cheapest and most accurate path in the system.

These are the questions people actually ask an inventory assistant, and every
one of them is a database query, not a reasoning problem. Answering them from
computed facts costs zero tokens, takes about a millisecond, and cannot
hallucinate a number.

Everything here reads from the fact layer, so the figures match the app's
Reports screen exactly.
"""

from __future__ import annotations

import json
import re
from dataclasses import dataclass
from typing import Any, Dict, List, Optional, Tuple

import conversation
import naming
import language
import money
import persona
# Re-exported: nodes.py routes on these before spending a model call.
from conversation import external_topic, is_frustrated  # noqa: F401
from facts import (
    DEAD_STOCK_DEFAULT_DAYS,
    EXPIRY_SOON_DAYS,
    LOW_MARGIN_PCT,
    InventoryFacts,
    ProductFact,
)
from resolver import resolver_for

MAX_TABLE_ROWS = 20


@dataclass
class DeterministicAnswer:
    """A complete answer produced without a model call.

    `clarification_options` is populated when the answer is a question about
    which product was meant, so the client can render them as tappable chips
    instead of making the user retype a name.

    `kind` tells the client which widget to render. Sniffing the prose for
    markdown tables works until the wording changes; declaring the shape here
    means the UI renders on structured data instead.
    """

    text: str
    clarification_options: Optional[List[Dict[str, Any]]] = None
    kind: str = "prose"
    # The rows behind a list answer, so the client can render tappable cards
    # instead of re-parsing the markdown table it was handed.
    items: Optional[List[Dict[str, Any]]] = None
    # Only explicit whole-catalog snapshot / health audit answers should attach
    # the global Inventory health card.
    include_stats: bool = False
    # Optional structured visualization matched to the user's question.
    visual: Optional[Dict[str, Any]] = None

    def __post_init__(self) -> None:
        if self.clarification_options:
            self.kind = "clarification"
        elif self.kind == "prose" and "\n| " in self.text:
            self.kind = "report"


def item_rows(products: List[ProductFact], limit: int = MAX_TABLE_ROWS) -> List[Dict[str, Any]]:
    """The structured form of a list answer, for the client's cards."""
    return [
        {
            "id": p.id,
            "barcode": p.barcode,
            "name": p.name,
            "stock": p.quantity,
            "available": p.available_qty,
            "threshold": p.min_threshold,
            "category": p.category,
            "unit": p.unit,
            "suggested_reorder_qty": p.suggested_reorder_qty,
            "days_of_cover": (
                None if p.days_of_supply >= 999 else round(p.days_of_supply, 1)
            ),
            "health": p.health,
        }
        for p in products[:limit]
    ]


_money = money.money


def _cover(p: ProductFact) -> str:
    if p.daily_burn_rate <= 0:
        return "no sales"
    if p.days_of_supply >= 999:
        return "-"
    return f"{p.days_of_supply:.0f}d"


def _health_label(health: str) -> str:
    return {
        "at_risk": "At Risk",
        "dead_stock": "Dead Stock",
        "no_history": "Not Tracked",
        "overstocked": "Overstocked",
        "optimal": "Healthy",
        "out_of_stock": "Out of stock",
        "low_stock": "Low stock",
    }.get(health, health.title())


def _standing(p: ProductFact) -> str:
    """What to call this product's state right now.

    The health quadrant is about pace: 26 days of cover is healthy, and no sales
    on record is "not tracked". Below its own minimum it needs attention either
    way, and "Healthy" next to 5 of 12 reads as a mistake.
    """
    if p.is_out_of_stock:
        return "out_of_stock"
    if p.is_low_stock and p.health in {"optimal", "no_history"}:
        return "low_stock"
    return p.health


def _bar_chart_visual(
    title: str,
    items: List[Dict[str, Any]],
    *,
    subtitle: Optional[str] = None,
    unit: str = "",
    format_kind: str = "number",
    limit: int = 8,
) -> Optional[Dict[str, Any]]:
    trimmed = [i for i in items if i.get("label")][:limit]
    if not trimmed:
        return None
    visual: Dict[str, Any] = {
        "type": "bar_chart",
        "title": title,
        "unit": unit,
        "format": format_kind,
        "items": trimmed,
    }
    if subtitle:
        visual["subtitle"] = subtitle
    return visual


def _metrics_visual(
    title: str,
    metrics: List[Dict[str, Any]],
    *,
    subtitle: Optional[str] = None,
) -> Optional[Dict[str, Any]]:
    if not metrics:
        return None
    visual: Dict[str, Any] = {
        "type": "metrics",
        "title": title,
        "metrics": metrics,
    }
    if subtitle:
        visual["subtitle"] = subtitle
    return visual


def _product_visual(p: ProductFact) -> Dict[str, Any]:
    margin: Optional[float] = None
    margin_pct: Optional[float] = None
    if not p.margin_anomaly and p.selling_price > 0 and p.cost_price > 0:
        margin = round(p.unit_margin, 2)
        margin_pct = round((p.unit_margin / p.selling_price) * 100.0, 1)
    days_of_cover = (
        None
        if p.daily_burn_rate <= 0 or p.days_of_supply >= 999
        else round(p.days_of_supply, 1)
    )
    return {
        "type": "product_card",
        "name": p.name,
        "barcode": p.barcode,
        "category": p.category,
        "stock": p.quantity,
        "available": p.available_qty,
        "held": p.held_quantity,
        "threshold": p.min_threshold,
        "unit": p.unit or "units",
        "cost_price": round(p.cost_price, 2),
        "selling_price": round(p.selling_price, 2),
        "margin": margin,
        "margin_pct": margin_pct,
        "health": _standing(p),
        "status_label": _health_label(_standing(p)),
        "days_of_cover": days_of_cover,
        "burn_rate": round(p.daily_burn_rate, 2),
        "location": p.location,
        "suggested_reorder_qty": p.suggested_reorder_qty,
        "stock_value": round(p.stock_value, 2),
    }


def _snapshot_metrics(facts: InventoryFacts, *, can_view_invoices: bool = True) -> Dict[str, Any]:
    s = facts.summary(include_invoices=can_view_invoices)
    metrics: List[Dict[str, Any]] = [
        {"label": "Retail value", "value": round(s["total_inventory_value"], 2), "format": "currency", "tone": "primary"},
        {"label": "What it cost you", "value": round(s["total_cost_value"], 2), "format": "currency", "tone": "neutral"},
        {"label": "Profit if all is sold", "value": round(s["unrealized_margin"], 2), "format": "currency", "tone": "success" if s["unrealized_margin"] >= 0 else "danger"},
        {"label": "Needs reorder", "value": s["reorder_count"], "format": "count", "tone": "warning" if s["reorder_count"] > 0 else "success"},
    ]
    if facts.history_is_reliable:
        metrics.append({"label": "Dead stock cost", "value": round(s["dead_stock_value"], 2), "format": "currency", "tone": "warning" if s["dead_stock_count"] > 0 else "neutral"})
    if can_view_invoices and s.get("realized_margin_lines"):
        metrics.append({"label": "Profit made so far", "value": round(s.get("realized_margin", 0.0), 2), "format": "currency", "tone": "success" if s.get("realized_margin", 0.0) >= 0 else "danger"})
    return _metrics_visual("Your stock now", metrics, subtitle=f"{s['total_products']} products") or {}


def wants_snapshot(question: str) -> bool:
    q = (question or "").lower()
    return _any(q, [
        "summary", "snapshot", "stats", "metrics", "overview", "dashboard",
        "inventory health", "health audit", "health check", "stock audit",
        "inventory audit", "full audit", "stock snapshot", "haal batao",
    ])


def stats_payload(facts: InventoryFacts) -> str:
    """The `[STATS: {...}]` block the Flutter client parses for its metric cards."""
    s = facts.summary()
    return "\n\n[STATS: " + json.dumps(
        {
            "total": s["total_products"],
            "low": s["low_stock_count"],
            "out": s["out_of_stock_count"],
            "total_value": s["total_inventory_value"],
            "dead_stock": s["dead_stock_count"],
            "untracked": s["untracked_count"],
            "autopilot_recommendations_count": s["reorder_count"],
            "reorder": s["reorder_count"],
            # Do not spoof reorder counts as pending SO/PO orders; real open
            # order counts are not present on InventoryFacts.
            "pending": 0,
            "pending_po": 0,
            "pending_so": 0,
            "expiring_soon": s.get("expiring_soon_count", 0),
        }
    ) + "]"


def _table(headers: List[str], rows: List[str]) -> str:
    head = "| " + " | ".join(headers) + " |"
    sep = "| " + " | ".join([":---"] * len(headers)) + " |"
    return "\n".join([head, sep] + rows)


def _hi() -> bool:
    """Whether this turn is in Hinglish."""
    return language.is_hinglish("")


def _named(products: List[Any], limit: int = 3, hinglish: bool = False) -> str:
    """"**Milk**, **Atta** and 4 more": who a list is about, short enough to say."""
    names = [f"**{getattr(p, 'name', p)}**" for p in products]
    word = "aur" if hinglish else "and"
    if len(names) > limit:
        rest = len(names) - limit + 1
        return f"{', '.join(names[: limit - 1])} {f'aur {rest} cheezein' if hinglish else f'and {rest} more'}"
    return f" {word} ".join([", ".join(names[:-1]), names[-1]]) if len(names) > 1 else "".join(names)


def _no_history_note(facts: InventoryFacts) -> str:
    """Say plainly when the ledger cannot support demand-based conclusions."""
    if facts.history_is_reliable:
        return ""
    return (
        f"\n\n> Only {facts.summary()['history_coverage_pct']}% of products have sales "
        "recorded, so days of cover can't be worked out yet. Record stock-out as you sell."
    )


# ---------------------------------------------------------------------------
# Individual answers
# ---------------------------------------------------------------------------

def _priority_purchase(facts: InventoryFacts) -> str:
    candidates = facts.needs_reorder
    if not candidates:
        candidates = sorted(facts.products, key=lambda p: p.days_of_supply)
    if not candidates:
        return "You have no products yet."

    p = candidates[0]
    qty = p.suggested_reorder_qty or max(10, p.min_threshold * 2 - p.available_qty)
    if p.quantity <= 0:
        urgency = "it is out of stock"
    elif p.days_of_supply < 7:
        urgency = "under a week of stock left"
    elif p.is_low_stock:
        urgency = "it is below its minimum"
    else:
        urgency = "it runs out soonest"

    rows = [
        f"| Stock | **{p.quantity}**"
        + (f" (can sell {p.available_qty}, {p.held_quantity} kept aside)" if p.held_quantity else "")
        + " |",
        f"| Buy again at | {p.reorder_point} |",
        f"| Will last | {_cover(p)} |",
        f"| Supplier | {p.vendor_name or '-'}, {p.lead_time_days} days |",
    ]
    return (
        (
            f"Abhi **{qty} {p.name}** mangwaiye, "
            + ("yeh khatam hai." if p.quantity <= 0 else "yeh sabse pehle khatam hoga.")
            if _hi()
            else f"Order **{qty} {p.name}** now: {urgency}."
        )
        + "\n\n"
        + _table(["Detail", "Value"], rows)
        + f"\n\nSay **\"Order {qty} units of {p.name}\"** and I'll raise it."
        + _no_history_note(facts)
    )


def _reorder_list(facts: InventoryFacts) -> str:
    items = facts.needs_reorder
    if not items:
        return (
            persona.flavour(
                "fine",
                "Abhi kuch mangwane ki zaroorat nahi, sab bharpoor hai."
                if _hi()
                else "Nothing needs reordering. Every product is above its reorder point.",
                _hi(),
            )
            + _no_history_note(facts)
        )
    rows = [
        f"| **{p.name}** | **{p.available_qty}** | {p.reorder_point} | "
        f"{_cover(p)} | **+{p.suggested_reorder_qty}** |"
        for p in items[:MAX_TABLE_ROWS]
    ]
    extra = (
        f"\n\n_{len(items) - MAX_TABLE_ROWS} more below reorder point._"
        if len(items) > MAX_TABLE_ROWS
        else ""
    )
    return (
        (
            f"Sabse pehle **{items[0].suggested_reorder_qty} {items[0].name}** mangwaiye. "
            f"Kul **{len(items)}** cheezein reorder point pe hain."
            if _hi()
            else f"Order **{items[0].suggested_reorder_qty} {items[0].name}** first. "
            f"**{len(items)} product{'s are' if len(items) != 1 else ' is'}** at or below "
            f"reorder point."
        )
        + "\n\n"
        + _table(["Product", "Available", "Reorder pt", "Cover", "Order"], rows)
        + extra
        + _no_history_note(facts)
    )


def _health_audit(facts: InventoryFacts) -> str:
    s = facts.summary()
    ranked = sorted(
        facts.products,
        key=lambda p: (
            {"at_risk": 0, "dead_stock": 1, "no_history": 2, "overstocked": 3, "optimal": 4}.get(p.health, 5),
            p.days_of_supply,
        ),
    )
    rows = [
        f"| **{p.name}** | **{p.quantity}** | {p.min_threshold} | "
        f"{p.daily_burn_rate:.2f} | {_cover(p)} | {_health_label(p.health)} |"
        for p in ranked[:MAX_TABLE_ROWS]
    ]
    return (
        f"**{s['at_risk_count']}** of your **{s['total_products']}** products are at risk "
        f"and **{s['reorder_count']}** need reordering.\n\n"
        f"- **{_money(s['total_inventory_value'])}** retail value\n"
        f"- **{s['at_risk_count']}** at risk (under 14 days of cover or out of stock)\n"
        + (
            f"- **{s['dead_stock_count']}** dead stock, tying up **{_money(s['dead_stock_value'])}** at cost\n"
            if facts.history_is_reliable
            else f"- **{s['untracked_count']}** with no movement recorded (demand not tracked)\n"
        )
        + f"- **{s['overstocked_count']}** overstocked (over 90 days of cover)\n"
        f"- **{s['reorder_count']}** below reorder point\n\n"
        f"#### Priority items\n\n"
        + _table(
            ["Product", "Stock", "Min", "Burn/day", "Cover", "Status"], rows
        )
        + _no_history_note(facts)
    )


def _short_items(facts: InventoryFacts, question: str = "") -> List[ProductFact]:
    """What is out or low. Asked only what is *out*, low stock is not the answer."""
    q = (question or "").lower()
    only_out = re.search(r"out of stock|stockout|finished|khatam", q) and not re.search(
        r"\blow\b|\bkam\b|threshold|alert", q
    )
    return list(facts.out_of_stock) + ([] if only_out else list(facts.low_stock))


def _low_stock(facts: InventoryFacts, question: str = "") -> str:
    combined = _short_items(facts, question)
    out = [p for p in combined if p.is_out_of_stock]
    low = [p for p in combined if not p.is_out_of_stock]
    hinglish = language.is_hinglish(question)
    if not combined and facts.low_stock:
        if hinglish:
            return f"Kuch khatam nahi hua, par {_named(facts.low_stock, hinglish=True)} kam hai."
        return f"Nothing is out of stock, but {_named(facts.low_stock)} is getting low."
    if not combined:
        return persona.flavour(
            "fine",
            "Kuch bhi kam nahi hai, saari shelves bhari hain."
            if hinglish
            else "Nothing is running low. Every product is above its minimum.",
            hinglish,
        )
    rows = [
        f"| **{p.name}** | **{p.quantity}** | {p.min_threshold} | {_cover(p)} | "
        f"{'Out of stock' if p.is_out_of_stock else 'Low stock'} |"
        for p in combined[:MAX_TABLE_ROWS]
    ]
    extra = (
        f"\n\n_{len(combined) - MAX_TABLE_ROWS} more not shown._"
        if len(combined) > MAX_TABLE_ROWS
        else ""
    )
    said = []
    if out:
        said.append(
            f"{_named(out, hinglish=True)} khatam {'hai' if len(out) == 1 else 'hain'}."
            if hinglish
            else f"{_named(out)} {'is' if len(out) == 1 else 'are'} out of stock."
        )
    if low:
        said.append(
            (
                f"{_named(low, hinglish=True)} bhi kam {'hai' if len(low) == 1 else 'hain'}."
                if out
                else f"{_named(low, hinglish=True)} kam bach{'a hai' if len(low) == 1 else 'e hain'}."
            )
            if hinglish
            else f"{_named(low)} {'is' if len(low) == 1 else 'are'} running low."
        )
    return (
        persona.flavour("short" if out else "", " ".join(said), hinglish)
        + "\n\n"
        + _table(["Product", "Stock", "Min", "Cover", "Status"], rows)
        + extra
    )


_DAY_WINDOW_RE = re.compile(
    r"(?:(?:next|last|past|agle|pichle|pichhle)\s+)?(\d+)\s*(?:days?|din)",
    re.IGNORECASE,
)


def parse_day_window(question: str, default: int, *, lo: int = 1, hi: int = 365) -> int:
    """Read a day window from the question, else ``default``."""
    q = question or ""
    if re.search(r"\b(this week|is hafte|agle hafte|next week)\b", q, re.IGNORECASE):
        return 7
    match = _DAY_WINDOW_RE.search(q)
    if not match:
        # Bare "60 din" / "30 days" without a leading next/last.
        bare = re.search(r"\b(\d+)\s*(?:days?|din)\b", q, re.IGNORECASE)
        match = bare
    if not match:
        return default
    try:
        days = int(match.group(1))
    except (TypeError, ValueError):
        return default
    return max(lo, min(hi, days))


def _dead_stock(facts: InventoryFacts, question: str = "") -> str:
    hinglish = language.is_hinglish(question)
    window = parse_day_window(question, DEAD_STOCK_DEFAULT_DAYS)
    if not facts.history_is_reliable:
        s = facts.summary()
        if hinglish:
            return (
                f"Abhi nahi bata sakti: **{s['untracked_count']} of {s['total_products']}** "
                "products ki sales record nahi ho rahi. Stock-out likhna shuru karo, "
                "phir dead stock dikhaungi."
            )
        return (
            f"I can't tell yet: **{s['untracked_count']} of your {s['total_products']}** "
            f"products have no stock movement recorded in {facts.window_days} days. That "
            "means it isn't being tracked, not that they aren't selling. Record stock-out "
            "as you sell and I can show you."
        )

    items = facts.dead_stock_in_window(window)
    effective_window = min(window, facts.window_days)
    window_note = (
        (
            f"\n\n> History abhi sirf last **{facts.window_days}** din ki hai, "
            f"isliye **{effective_window}** din ka check kiya hai."
            if hinglish
            else f"\n\n> History covers the last **{facts.window_days}** days, "
            f"so I checked **{effective_window}** days instead of **{window}**."
        )
        if window > facts.window_days
        else ""
    )
    if not items:
        if hinglish:
            return (
                f"Dead stock nahi hai — har product last **{effective_window}** din mein "
                f"kam se kam ek baar bika hai." + window_note
            )
        return (
            f"No dead stock — every product has moved at least once in the last "
            f"{effective_window} days." + window_note + _no_history_note(facts)
        )
    tied = sum(p.cost_value for p in items)
    rows = [
        f"| **{p.name}** | **{p.quantity}** | {_money(p.cost_value)} | "
        f"{p.days_since_last_sale if p.days_since_last_sale is not None else f'{effective_window}+'}d |"
        for p in items[:MAX_TABLE_ROWS]
    ]
    n = len(items)
    top = max(items, key=lambda p: p.cost_value)
    if hinglish:
        lead = (
            f"**{n} product{'s' if n != 1 else ''}** **{effective_window}** din se nahi "
            f"bike, **{_money(tied)}** fansa hai. Sabse zyada **{top.name}** mein.\n\n"
        )
    else:
        lead = (
            f"**{n} product{'s' if n != 1 else ''}** {'have' if n != 1 else 'has'} not sold "
            f"in {effective_window} days, tying up **{_money(tied)}**. "
            f"Clear **{top.name}** first.\n\n"
        )
    return (
        lead
        + _table(["Product", "Stock", "Cost tied up", "Last sold"], rows)
        + window_note
    )


def _overstocked(facts: InventoryFacts) -> str:
    items = sorted(facts.overstocked, key=lambda p: -p.days_of_supply)
    if not items:
        return "You do not have too much of anything. Nothing will last more than 90 days."
    rows = [
        f"| **{p.name}** | **{p.quantity}** | {_cover(p)} | {_money(p.cost_value)} |"
        for p in items[:MAX_TABLE_ROWS]
    ]
    return (
        f"{_named(items)} {'holds' if len(items) == 1 else 'hold'} more than 90 days "
        "of sales. Buy less next time.\n\n"
        + _table(["Product", "Stock", "Cover", "Cost tied up"], rows)
    )


def _runs_out_first(facts: InventoryFacts) -> str:
    moving = [p for p in facts.products if p.daily_burn_rate > 0]
    if not moving:
        return (
            f"I can't tell yet: no sales are recorded in the last {facts.window_days} days. "
            "Record stock-out as you sell and I can."
        )
    moving.sort(key=lambda p: p.days_of_supply)
    rows = [
        f"| **{p.name}** | **{p.quantity}** | {p.daily_burn_rate:.2f} | "
        f"**{p.days_of_supply:.0f} days** | {p.lead_time_days}d |"
        for p in moving[:MAX_TABLE_ROWS]
    ]
    first = moving[0]
    spare = int(first.days_of_supply - first.lead_time_days)
    days = f"{first.days_of_supply:.0f}"
    if first.quantity <= 0:
        lead = (
            f"**{first.name}** toh khatam ho chuka hai. Aaj hi mangwa lijiye."
            if _hi()
            else f"**{first.name}** is already finished. Order it today."
        )
    elif _hi():
        lead = f"Sabse pehle **{first.name}** khatam hoga, kareeb **{days} din** mein. " + (
            f"**{spare}** din ke andar mangwa lijiye." if spare > 0 else "Aaj hi mangwa lijiye."
        )
    else:
        lead = f"**{first.name}** runs out first, in about **{days} days**. " + (
            f"Order it within {spare} days." if spare > 0 else "Order it today."
        )
    return (
        lead
        + "\n\n"
        + _table(["Product", "Stock", "Burn/day", "Runs out in", "Lead time"], rows)
    )


def _valuation(facts: InventoryFacts, *, can_view_invoices: bool = True) -> str:
    s = facts.summary(include_invoices=can_view_invoices)
    rows = [
        f"| Retail value | **{_money(s['total_inventory_value'])}** |",
        f"| What it cost you | **{_money(s['total_cost_value'])}** |",
        f"| Profit if all is sold | **{_money(s['unrealized_margin'])}** |",
        *(
            [f"| Profit made so far | **{_money(s.get('realized_margin', 0.0))}** |"]
            if can_view_invoices
            else []
        ),
        *([f"| Dead stock at cost | **{_money(s['dead_stock_value'])}** |"]
          if facts.history_is_reliable else []),
        f"| Products | **{s['total_products']}** |",
    ]
    if s["held_units"]:
        rows.append(f"| Units held / reserved | **{s['held_units']}** |")
    return (
        (
            f"Aapka stock **{_money(s['total_inventory_value'])}** ka hai, laagat "
            f"**{_money(s['total_cost_value'])}**."
            if _hi()
            else f"Your stock is worth **{_money(s['total_inventory_value'])}** at selling price, "
            f"**{_money(s['total_cost_value'])}** at cost."
        )
        + "\n\n"
        + _table(["Metric", "Amount"], rows)
    )


def _summary(facts: InventoryFacts) -> str:
    s = facts.summary()
    rows = [
        f"| Products | **{s['total_products']}** |",
        f"| Low stock | **{s['low_stock_count']}** |",
        f"| Out of stock | **{s['out_of_stock_count']}** |",
        f"| At risk (<14d cover) | **{s['at_risk_count']}** |",
        (
            f"| Dead stock | **{s['dead_stock_count']}** |"
            if facts.history_is_reliable
            else f"| Movement not tracked | **{s['untracked_count']}** |"
        ),
        f"| Needs reorder | **{s['reorder_count']}** |",
        f"| Retail value | **{_money(s['total_inventory_value'])}** |",
        f"| What it cost you | **{_money(s['total_cost_value'])}** |",
    ]
    out, low = s["out_of_stock_count"], s["low_stock_count"]
    return (
        (
            f"Dukaan mein **{s['total_products']} products** hain, "
            f"**{_money(s['total_inventory_value'])}** ke. "
            + (f"**{out}** khatam, **{low}** kam." if out or low else "Sab bharpoor hai!")
            if _hi()
            else f"You have **{s['total_products']} products** worth "
            f"**{_money(s['total_inventory_value'])}**. "
            + (f"**{out}** out of stock, **{low}** low." if out or low else "Nothing is low.")
        )
        + "\n\n"
        + _table(["Metric", "Value"], rows)
        + _no_history_note(facts)
    )


def _all_products(facts: InventoryFacts) -> str:
    if not facts.products:
        return "You have no products yet."
    items = sorted(facts.products, key=lambda p: p.name.lower())
    shown = items[:25]
    rows = [
        f"| **{p.name}** | `{p.barcode}` | **{p.quantity}** | {p.min_threshold} | "
        f"{p.category} | {_money(p.selling_price)} |"
        for p in shown
    ]
    note = " (showing first 25)" if len(items) > 25 else ""
    return (
        f"**{len(items)} products**{note}:\n\n"
        + _table(["Product", "Barcode", "Stock", "Min", "Category", "Price"], rows)
    )


def _top_by_stock(facts: InventoryFacts, question: str) -> str:
    nums = re.findall(r"\b(\d+)\b", question)
    n = min(int(nums[0]), 25) if nums else 5
    items = sorted(facts.products, key=lambda p: -p.quantity)[:n]
    if not items:
        return "You have no products yet."
    rows = [
        f"| **{p.name}** | **{p.quantity}** | {p.category} | {_money(p.stock_value)} |"
        for p in items
    ]
    return (
        f"**Top {len(items)} products by stock level:**\n\n"
        + _table(["Product", "Stock", "Category", "Stock value"], rows)
    )


def _best_sellers(facts: InventoryFacts, question: str) -> str:
    moving = [p for p in facts.products if p.units_out_window > 0]
    if not moving:
        return (
            f"I can't rank sellers yet: no sales are recorded in the last "
            f"{facts.window_days} days."
        )
    nums = re.findall(r"\b(\d+)\b", question)
    n = min(int(nums[0]), 25) if nums else 10
    moving.sort(key=lambda p: -p.units_out_window)
    rows = [
        f"| **{p.name}** | **{p.units_out_window}** | "
        f"{p.daily_burn_rate:.2f} | **{p.quantity}** | {_cover(p)} |"
        for p in moving[:n]
    ]
    return (
        persona.flavour(
            "hit",
            f"**{moving[0].name}** sabse zyada bikta hai: {facts.window_days} din mein "
            f"**{moving[0].units_out_window}**."
            if _hi()
            else f"**{moving[0].name}** sells best: **{moving[0].units_out_window}** in "
            f"{facts.window_days} days.",
            _hi(),
        )
        + (
            f" {'Phir' if _hi() else 'Next:'} {_named(moving[1:n][:2], hinglish=_hi())}."
            if moving[1:n]
            else ""
        )
        + "\n\n"
        + _table(
            ["Product", f"Sold ({facts.window_days}d)", "Burn/day", "Stock", "Cover"],
            rows,
        )
    )


def _product_detail(p: ProductFact, facts: InventoryFacts) -> str:
    stock = f"**{p.quantity} {p.unit or 'units'}**"
    if p.has_pack:
        stock += f" ({p.in_packs(p.quantity)})"
    rows = [f"| Stock | {stock} |", f"| Barcode | `{p.barcode}` |"]
    if p.held_quantity:
        rows.append(f"| Can sell | **{p.available_qty}** ({p.held_quantity} kept aside) |")
    rows.append(f"| Low stock limit | {p.min_threshold} |")
    if p.daily_burn_rate > 0:
        rows.append(f"| Sells in a day | {p.daily_burn_rate:.2f} |")
        rows.append(f"| Will last | **{_cover(p)}** |")
        rows.append(f"| Sold ({facts.window_days}d) | {p.units_out_window} units |")
    else:
        rows.append(f"| Sales | none in {facts.window_days} days |")
    rows.append(f"| Status | **{_health_label(_standing(p))}** |")
    if p.selling_price:
        rows.append(f"| Price | {_money(p.selling_price)} |")
    if p.cost_price:
        rows.append(f"| Cost | {_money(p.cost_price)} |")
    if p.margin_anomaly:
        if p.cost_price == 0:
            rows.append("| Profit | the cost price is 0, so I cannot tell |")
        else:
            rows.append(
                f"| Profit | no profit: it sells for {_money(p.selling_price)} and "
                f"costs {_money(p.cost_price)} |"
            )
    elif p.selling_price or p.cost_price:
        pct = (p.unit_margin / p.selling_price * 100) if p.selling_price else 0.0
        rows.append(f"| Profit on one | **{_money(p.unit_margin)}** ({pct:.0f}%) |")
    if p.location:
        rows.append(f"| Location | {p.location} |")
    if p.needs_reorder:
        rows.append(f"| Buy again at | {p.reorder_point} units |")
        rows.append(f"| Buy | **+{p.suggested_reorder_qty} units** |")
    if _hi():
        lead = (
            f"**{p.name}** khatam hai!"
            if p.quantity <= 0
            else f"**{p.name}** ke {stock} hain" + (", thoda kam hai." if p.is_low_stock else ".")
        )
        if p.held_quantity and p.quantity > 0:
            lead += f" Inmein se **{p.available_qty}** bech sakte hain."
    else:
        held = f", {p.available_qty} of them free to sell" if p.held_quantity else ""
        lead = (
            f"**{p.name}** is finished."
            if p.quantity <= 0
            else f"You have {stock} of **{p.name}**{held}." + (" That's running low." if p.is_low_stock else "")
        )
    return (
        f"{lead}\n\n"
        + _table(["Detail", "Value"], rows)
    )


def _order_log(facts: InventoryFacts, company_id: str) -> Optional[str]:
    try:
        from inventory_db import db_instance

        ledger = db_instance._get_company(company_id).get("action_ledger", [])
    except Exception:
        ledger = []
    if not ledger:
        return "No AI-executed actions have been recorded yet for this company."

    rows = []
    for item in reversed(ledger[-15:]):
        ts = str(item.get("timestamp", "")).replace("T", " ")[:16]
        action = str(item.get("action", "action")).replace("_", " ").title()
        product = item.get("product_name") or item.get("barcode") or "-"
        if action == "Update Stock":
            detail = f"{item.get('old_stock')} to **{item.get('new_stock')}** ({item.get('qty_change', 0):+d})"
        elif action == "Create Purchase Order":
            detail = f"PO {item.get('po_id')} | {item.get('reorder_qty')} units | {_money(item.get('total_cost', 0))}"
        elif action == "Transfer Stock":
            detail = f"{item.get('qty')} units to {item.get('to_location')}"
        elif action == "Audit Inventory":
            detail = f"set to **{item.get('actual_stock')}** ({item.get('discrepancy', 0):+d})"
        elif action == "Set Min Threshold":
            detail = f"{item.get('old_threshold')} to **{item.get('new_threshold')}**"
        else:
            detail = str(item.get("details", "logged"))[:60]
        rows.append(f"| {ts} | **{action}** | {product} | {detail} |")

    return "### Recent AI action log\n\n" + _table(
        ["When", "Action", "Product", "Detail"], rows
    )


def _growth_plan(facts: InventoryFacts, repeat: bool = False) -> str:
    s = facts.summary()
    risk = facts.needs_reorder
    dead = sorted(facts.dead_stock, key=lambda p: -p.cost_value)
    top_risk = risk[0].name if risk else "your low stock"
    top_dead = dead[0].name if dead else "your slowest movers"
    hi = _hi()
    todo: List[Tuple[str, str, str]] = []
    if risk:
        todo.append((
            ("Khatam hone wala maal mangwaiye", f"**{len(risk)}** cheezein kam hain. Pehle **{top_risk}**", "Grahak khaali haath nahi jayega")
            if hi else
            ("Fill what is running out", f"Order **{len(risk)}** low products. Start with **{top_risk}**", "You lose sales when it is empty")
        ))
    if not facts.history_is_reliable:
        todo.append((
            ("Stock ka aana jaana likhiye", "Abhi bahut kam products ka hisaab likha hai", "Tab bata paungi kya bikta hai aur kya nahi")
            if hi else
            ("Write down stock in and out", "Only a few products have this now", "Then I can tell you what sells and what does not")
        ))
    elif dead:
        todo.append((
            ("Ruka hua maal nikaliye", f"**{_money(s['dead_stock_value'])}** ka maal **{s['dead_stock_count']}** products mein ruka hai. Pehle **{top_dead}**", "Paisa wapas haath mein")
            if hi else
            ("Clear what does not sell", f"**{_money(s['dead_stock_value'])}** is stuck in **{s['dead_stock_count']}** products. Start with **{top_dead}**", "You get your cash back")
        ))
    if s["overstocked_count"]:
        todo.append((
            ("Zyada pada maal kam mangwaiye", f"**{s['overstocked_count']}** products 90 din se zyada chalenge", "Paisa maal mein nahi atkega")
            if hi else
            ("Buy less of what you have a lot of", f"**{s['overstocked_count']}** products will last over 90 days", "Less cash stuck in stock")
        ))
    if not todo:
        todo.append((
            ("Best sellers bhare rakhiye", "Abhi sab theek hai", "Bikri rukegi nahi")
            if hi else
            ("Keep your best sellers full", "All looks good right now", "Sales do not stop")
        ))
    rows = [f"| **{n}. {what}** | {how} | {why} |" for n, (what, how, why) in enumerate(todo, start=1)]
    if repeat:
        # Asked twice means the list didn't land. Stop listing, start doing.
        offer = (
            f"Say *order what each low stock item needs* and I'll draft all "
            f"**{len(risk)}** purchase orders for you to check."
            if risk
            else "Say *restock all low stock items to their minimum* to fix it."
        )
        return (
            f"Rather than list them again: **{len(risk)}** products are below their "
            "reorder point"
            + (f", starting with **{top_risk}**" if risk else "")
            + f". {offer}"
        )

    return (
        (
            "Growth ke liye "
            + (f"pehle **{top_risk}** mangwaiye. " if risk else "best sellers kabhi khatam mat hone dijiye. ")
            + (
                f"Phir **{top_dead}** pe offer lagaiye, paisa khulega."
                if facts.history_is_reliable and dead
                else "Phir jo zyada pada hai, uska order kam kijiye."
            )
            if hi
            else "For growth, "
            + (f"order **{top_risk}** first. " if risk else "keep your best sellers in stock. ")
            + (
                f"Then sell off **{top_dead}** to get cash back."
                if facts.history_is_reliable and dead
                else "Then buy less of what you have a lot of."
            )
        )
        + "\n\n"
        + _table(["Kya karein", "Kaise", "Kyun"] if hi else ["What to do", "How", "Why"], rows)
        + _no_history_note(facts)
    )


def _expiry(facts: InventoryFacts, question: str = "") -> str:
    """Answer from real batch rows when they exist; otherwise say so."""
    hinglish = language.is_hinglish(question)
    window = parse_day_window(question, EXPIRY_SOON_DAYS)
    soon = facts.expiring_soon(window)
    expired = facts.expired_batches()

    if not facts.batches:
        if hinglish:
            return (
                "Koi batch record nahi hai, isliye expiry nahi bata sakti. Batches "
                "screen pe expiry date daalo."
            )
        return (
            "There are no batch records yet, so I have no expiry dates to read. Add "
            "them on the Batches screen."
        )

    if not soon and not expired:
        if hinglish:
            return (
                f"Agle **{window}** din mein kuch expire nahi ho raha."
            )
        return (
            f"Nothing expires within **{window}** days. I checked "
            f"**{len(facts.batches)}** batches."
        )

    rows = []
    for b in (expired + soon)[:MAX_TABLE_ROWS]:
        when = b.expiry_date.date().isoformat() if b.expiry_date else "-"
        days = b.days_until_expiry()
        status = "Expired" if (days is not None and days < 0) or b.status == "expired" else f"{days}d"
        name = b.product_name or b.product_id or "-"
        rows.append(
            f"| **{name}** | `{b.batch_number or b.id}` | **{b.quantity}** | "
            f"{when} | {status} |"
        )
    extra = ""
    total = len(expired) + len(soon)
    if total > MAX_TABLE_ROWS:
        extra = f"\n\n_{total - MAX_TABLE_ROWS} more not shown._"

    n = len(soon)
    lead = f"**{n}** batch{'es' if n != 1 else ''} expire{'' if n != 1 else 's'} within **{window}** days"
    if hinglish:
        lead = f"**{n}** batches **{window}** din mein expire honge"
    if expired:
        lead += (
            f", aur **{len(expired)}** expire ho chuke hain"
            if hinglish
            else f", and **{len(expired)}** already expired"
        )
    lead += "."
    if soon:
        first, left = soon[0], soon[0].days_until_expiry()
        who = first.product_name or first.product_id or first.batch_number
        when_ = "today" if left == 0 else f"in {left} day{'s' if left != 1 else ''}"
        lead += (
            f" Pehle **{who}**, {'aaj' if left == 0 else f'{left} din mein'}."
            if hinglish
            else f" First is **{who}**, {when_}."
        )
    lead += "\n\n"
    return (
        lead
        + _table(["Product", "Batch", "Qty", "Expiry", "When"], rows)
        + extra
    )


def _overdue_collections(facts: InventoryFacts, question: str = "") -> str:
    """Receivables that are past due, grounded in invoice outstanding."""
    hinglish = language.is_hinglish(question)
    load_failed = any("invoice load failed" in w for w in facts.warnings)

    if load_failed and not facts.invoices:
        if hinglish:
            return (
                "Invoices abhi load nahi ho paye. Thodi der mein phir poochho."
            )
        return (
            "I could not open your invoices now. Try again in a moment."
        )

    if not facts.has_receivables_data:
        if hinglish:
            return (
                "Abhi koi sales invoice nahi hai, isliye kisi ka baki nahi dikha sakti."
            )
        return (
            "You have no sales invoices yet, so nobody is late to pay."
        )

    parties = facts.overdue_parties()
    if not parties:
        if hinglish:
            return (
                persona.flavour("fine", "Kisi ka payment late nahi hai.", True)
                + f" **{len(facts.invoices)}** invoices dekhe."
            )
        return (
            f"Nobody is late to pay today. I checked all **{len(facts.invoices)}** invoices "
            f"I have."
        )

    total = facts.total_overdue()
    rows = []
    for party in parties[:MAX_TABLE_ROWS]:
        top = party.invoices[0]
        invoice_label = top.invoice_number or top.id
        extra_inv = (
            f" +{party.invoice_count - 1}" if party.invoice_count > 1 else ""
        )
        rows.append(
            f"| **{party.customer_name}** | **{_money(party.overdue_amount)}** | "
            f"{party.invoice_count} | `{invoice_label}`{extra_inv} | "
            f"**{party.oldest_days}d** |"
        )
    extra = ""
    if len(parties) > MAX_TABLE_ROWS:
        extra = f"\n\n_{len(parties) - MAX_TABLE_ROWS} more not shown._"

    top = parties[0]
    if hinglish:
        lead = (
            (
                f"**{len(parties)}** logon se **{_money(total)}** lena baki hai, overdue ho chuka. "
                f"Sabse zyada **{top.customer_name}**: **{_money(top.overdue_amount)}**.\n\n"
                if len(parties) != 1
                else f"**{top.customer_name}** se **{_money(total)}** lena hai, **{top.oldest_days}** din "
                f"se overdue.\n\n"
            )
        )
    elif len(parties) == 1:
        lead = (
            f"**{top.customer_name}** owes **{_money(total)}**, "
            f"{top.oldest_days} days late.\n\n"
        )
    else:
        lead = (
            f"**{len(parties)} customers** owe **{_money(total)}** in late payments. "
            f"The most is **{top.customer_name}**: **{_money(top.overdue_amount)}**.\n\n"
        )
    return (
        lead
        + _table(
            ["Customer", "Overdue", "Invoices", "Oldest invoice", "Days overdue"], rows
        )
        + extra
    )


def _low_margin(facts: InventoryFacts, question: str = "") -> str:
    hinglish = language.is_hinglish(question)
    missing = facts.missing_cost_products()
    items = facts.low_margin_products()
    threshold = LOW_MARGIN_PCT

    missing_note = ""
    if missing:
        names = ", ".join(f"**{p.name}**" for p in missing[:8])
        extra_n = f" _+{len(missing) - 8} more_" if len(missing) > 8 else ""
        missing_note = (
            f"\n\n{names}{extra_n}: cost price nahi hai, isliye margin nahi nikla."
            if hinglish
            else f"\n\nNo cost price for {names}{extra_n}, so no margin for "
            f"{'them' if len(missing) != 1 else 'it'}."
        )

    if not items:
        if hinglish:
            empty = (
                f"Kisi bhi product ka margin **{threshold:.0f}%** se kam nahi hai."
            )
        else:
            empty = (
                f"No product is under a **{threshold:.0f}%** margin."
            )
        return empty + missing_note

    rows = []
    for p in items[:MAX_TABLE_ROWS]:
        pct = (p.unit_margin / p.selling_price) * 100.0 if p.selling_price else 0.0
        rows.append(
            f"| **{p.name}** | {_money(p.selling_price)} | "
            f"{_money(p.cost_price)} | **{_money(p.unit_margin)}** | **{pct:.1f}%** |"
        )
    n, worst = len(items), items[0]
    worst_pct = worst.unit_margin / worst.selling_price * 100 if worst.selling_price else 0.0
    if hinglish:
        lead = (
            f"**{n} product{'s' if n != 1 else ''}** ka margin **{threshold:.0f}%** se kam "
            f"hai. Sabse kam **{worst.name}**: **{worst_pct:.1f}%**.\n\n"
        )
    else:
        lead = (
            f"**{n} product{'s make' if n != 1 else ' makes'}** under **{threshold:.0f}%** "
            f"margin. Lowest is **{worst.name}** at **{worst_pct:.1f}%**.\n\n"
        )
    return (
        lead
        + _table(
            ["Product", "Price", "Cost", "Margin", "Margin %"],
            rows,
        )
        + missing_note
    )


def _product_price(p: ProductFact) -> str:
    rows = [
        f"| Selling price | **{_money(p.selling_price)}** |",
        f"| Cost price | **{_money(p.cost_price)}** |",
        f"| Stock | **{p.quantity} {p.unit or 'units'}** |",
    ]
    return (
        (
            f"**{p.name}** ka rate **{_money(p.selling_price)}** hai."
            if _hi()
            else f"**{p.name}** sells for **{_money(p.selling_price)}**."
        )
        + "\n\n"
        + _table(["Detail", "Value"], rows)
    )


def _product_margin(p: ProductFact) -> str:
    if p.cost_price == 0:
        return (
            f"**{p.name}** has a cost price of **0**, so there is no margin to work "
            f"out. It sells for **{_money(p.selling_price)}**. Set its cost price first."
        )
    if p.selling_price <= p.cost_price:
        return (
            f"**{p.name}** makes no margin: it sells for "
            f"**{_money(p.selling_price)}**, at or below its cost of "
            f"**{_money(p.cost_price)}**."
        )
    pct = p.unit_margin / p.selling_price * 100 if p.selling_price else 0.0
    rows = [
        f"| Selling price | **{_money(p.selling_price)}** |",
        f"| Cost price | **{_money(p.cost_price)}** |",
        f"| Unit margin | **{_money(p.unit_margin)}** |",
        f"| Margin % | **{pct:.1f}%** |",
        f"| Stock | **{p.quantity}** |",
    ]
    return (
        (
            f"Har **{p.name}** pe **{_money(p.unit_margin)}** bachte hain, "
            f"yaani **{pct:.1f}%** margin."
            if _hi()
            else f"**{p.name}** makes **{_money(p.unit_margin)}** a unit, "
            f"a **{pct:.1f}%** margin."
        )
        + "\n\n" + _table(["Detail", "Value"], rows)
    )


def _margin_anomalies(facts: InventoryFacts) -> str:
    items = facts.margin_anomalies
    if not items:
        return (
            "All good: every product has a cost price and sells above it."
        )
    rows = []
    for p in items[:MAX_TABLE_ROWS]:
        reason = (
            "cost is 0"
            if p.cost_price == 0
            else "selling price ≤ cost"
        )
        rows.append(
            f"| **{p.name}** | {_money(p.cost_price)} | "
            f"{_money(p.selling_price)} | {reason} |"
        )
    return (
        f"Check the prices of {_named(items)}: the cost is missing or not below the "
        "selling price.\n\n"
        + _table(["Product", "Cost", "Price", "Issue"], rows)
    )


def _setup_overview(facts: InventoryFacts) -> str:
    """What this workspace actually contains and how it is organised.

    "How is my inventory set up?" used to reach the model, which had no view of
    locations, categories or units and answered in generalities.
    """
    s = facts.summary()
    locations = facts.known_locations
    categories = sorted({(p.category or "").strip() for p in facts.products} - {""})
    for c in facts.categories or []:
        name = str(c.get("name", "")).strip()
        if name and name not in categories:
            categories.append(name)
    units = sorted({(p.unit or "").strip() for p in facts.products} - {""})
    vendors = sorted({(p.vendor_name or "").strip() for p in facts.products} - {""})
    multi = [p for p in facts.products if len(p.location_quantities or {}) > 1]

    def listed(values: List[str], limit: int = 12) -> str:
        if not values:
            return "_none configured_"
        shown = ", ".join(f"**{v}**" for v in values[:limit])
        return shown + (f" _+{len(values) - limit} more_" if len(values) > limit else "")

    rows = [
        f"| **Products** | {s['total_products']} |",
        f"| **Locations** | {listed(locations)} |",
        f"| **Categories** | {listed(categories)} |",
        f"| **Units** | {listed(units, 8)} |",
        f"| **Suppliers** | {listed(vendors, 8)} |",
        f"| **Stock held / reserved** | {s['held_units']} units |",
        f"| **Products in more than one location** | {len(multi)} |",
        f"| **Movement history** | {s['history_coverage_pct']}% of products, "
        f"last {facts.window_days} days |",
    ]

    detail = (
        "\n\n- **Low stock** is at or below that product's own threshold.\n"
        f"- **Days of cover** and dead stock come from the last {facts.window_days} days "
        "of movement."
    )
    gaps = []
    if not locations:
        gaps.append("no locations are configured, so stock has nowhere to sit")
    if not categories:
        gaps.append("no categories are in use, so filters and reports can't group anything")
    if not vendors:
        gaps.append("no suppliers are set, so purchase orders fall back to a default")
    if s["history_coverage_pct"] == 0:
        gaps.append("no stock movements are recorded, so demand can't be calculated")
    gap_note = (
        "\n\n> **Worth fixing:** " + "; ".join(gaps) + "."
        if gaps else ""
    )

    return (
        f"You track **{s['total_products']} products** in **{len(locations)}** "
        f"location{'s' if len(locations) != 1 else ''} and **{len(categories)}** "
        f"categor{'ies' if len(categories) != 1 else 'y'}.\n\n"
        + _table(["Setting", "Value"], rows)
        + detail
        + gap_note
    )


# ---------------------------------------------------------------------------
# Dispatch
# ---------------------------------------------------------------------------

_LOOKUP_RE = re.compile(
    r"(?:stock (?:of|for)|how (?:much|many)|quantity of|do i have|"
    r"check stock (?:of|for)?|level (?:of|for)|available)\s+(.+?)"
    r"(?:\?|$|\s+left|\s+in stock|\s+do i have|\s+hai|\s+hain)",
    re.IGNORECASE,
)

# "Fresh Apples ka stock kitna hai" / "kitna stock hai Fresh Apples"
_HINGLISH_LOOKUP_RE = re.compile(
    r"(?:(.+?)\s+(?:ka|ki|ke)\s+stock(?:\s+kitna|\s+kitne|\s+kitni)?(?:\s+hai|\s+hain)?)"
    r"|(?:(?:kitna|kitne|kitni)\s+stock(?:\s+hai|\s+hain)?\s+(.+))"
    r"|(?:stock\s+(?:kitna|kitne)\s+(?:hai|hain)?\s*(.+))",
    re.IGNORECASE,
)

_PRICE_RE = re.compile(
    r"\b(price|selling price|cost price|kitne ka|kitna ka|rate|daam|kimat)\b",
    re.IGNORECASE,
)
_MARGIN_RE = re.compile(
    r"\b(margin|markup|munafa|profit per|unit margin)\b",
    re.IGNORECASE,
)


# Asked about the shop as a whole. Matched on the entire message, because with
# one more word ("how much stock do I have of rice") it is about a product.
_WHOLE_SHOP = frozenset({
    "how much stock do i have", "how much stock is there", "how much stock do we have",
    "how many products do i have", "how many products do we have",
    "how many products are there", "how many items do i have", "total products",
    "total stock", "my stock", "how is my stock", "how is my shop", "how is my shop doing",
    "how's my shop doing", "stock kitna hai", "kitna stock hai", "kitna maal hai",
    "kitna saman hai", "maal kitna hai", "kitne products hai", "kitne products hain",
    "dukaan ka haal", "dukan ka haal",
})


def _any(question: str, phrases: List[str]) -> bool:
    return any(phrase in question for phrase in phrases)


def answer(
    question: str,
    facts: InventoryFacts,
    company_id: str = "default",
    business_type: str = "retail_store",
    history: Optional[List[Dict[str, str]]] = None,
    memory: Any = None,
    *,
    can_view_invoices: bool = True,
) -> Optional[DeterministicAnswer]:
    """Return a complete answer, or None to let the LLM handle it.

    [history] is read only to avoid repeating an answer word for word. Being
    asked the same thing twice means the first answer missed, so the second
    reply changes shape rather than reprinting itself.
    """
    if not (question or "").strip():
        return None

    # Greetings, "how can you help me", thanks, complaints, "are you a bot" —
    # everything that is talking rather than querying. These used to fall
    # through to the model and land on the inventory metrics table.
    asked = naming.hold(question, facts)
    chat = conversation.reply(asked, facts, business_type, history)
    if chat is not None:
        return DeterministicAnswer(naming.release(chat.text, facts), kind=chat.kind)

    found = _dispatch(
        asked, facts, company_id, business_type, history, memory,
        can_view_invoices=can_view_invoices,
    )
    if found is None:
        return None
    if asked != question:
        found.text = naming.release(found.text, facts)

    # "How do I grow, and what's trending?" is two questions. Answering the
    # half I can and ignoring the other half is what made the user ask three
    # more times.
    topic = external_topic(question)
    if topic and topic.lower() not in found.text.lower() and "can't see" not in found.text:
        found.text += conversation.scope_note(topic)
    return found


def _invoice_permission_denied(question: str) -> DeterministicAnswer:
    if language.is_hinglish(question):
        return DeterministicAnswer(
            "Aap invoices, late payments aur profit nahi dekh sakte. "
            "Admin se **View Invoices** chalu karvaiye.",
            kind="prose",
        )
    return DeterministicAnswer(
        "You are not allowed to see invoices, late payments or "
        "profit. Ask an admin to turn on **View Invoices** for you.",
        kind="prose",
    )


def _dispatch(
    question: str,
    facts: InventoryFacts,
    company_id: str,
    business_type: str,
    history: Optional[List[Dict[str, str]]],
    memory: Any = None,
    *,
    can_view_invoices: bool = True,
) -> Optional[DeterministicAnswer]:
    q = (question or "").lower().strip()
    if not q:
        return None

    if _any(q, [
        "exact one product", "one product", "exact product", "single product",
        "single item", "what to buy now", "should buy now", "top product to buy",
        "which product to buy", "exact item", "what should i buy", "most urgent",
        "highest priority", "priority purchase",
    ]):
        candidates = facts.needs_reorder or sorted(facts.products, key=lambda p: p.days_of_supply)
        return DeterministicAnswer(
            _priority_purchase(facts),
            visual=_product_visual(candidates[0]) if candidates else None,
        )

    if _any(q, [
        "order next", "what to order", "reorder next", "what to buy",
        "reorder suggestion", "reorder list", "autopilot", "should i order",
        "purchase plan", "replenish",
        "kya order", "order karna", "kya mangwana", "reorder karna",
        "kya order karun", "kya order karu",
    ]):
        reorder = facts.needs_reorder
        chart = (
            _bar_chart_visual(
                "Suggested reorder quantities",
                [
                    {
                        "label": p.name,
                        "value": p.suggested_reorder_qty,
                        "secondary": f"avail {p.available_qty}",
                        "tone": "danger" if p.quantity <= 0 else "warning",
                    }
                    for p in reorder
                    if p.suggested_reorder_qty > 0
                ],
                unit="units",
            )
            if len(reorder) >= 2
            else None
        )
        return DeterministicAnswer(
            _reorder_list(facts),
            items=item_rows(reorder),
            visual=chart,
        )

    if _any(q, [
        "order log", "log table", "ledger", "transaction history", "po log",
        "order history", "action ledger", "audit log", "recent actions",
    ]):
        return DeterministicAnswer(_order_log(facts, company_id))

    if _any(q, [
        "inventory audit", "stock audit", "health audit", "audit report",
        "audit table", "inventory health", "health check", "full audit",
    ]):
        return DeterministicAnswer(
            _health_audit(facts),
            include_stats=True,
            visual=_snapshot_metrics(facts, can_view_invoices=can_view_invoices),
        )

    if _any(q, [
        "overdue", "over due", "payment due", "payments due", "collections",
        "receivable", "receivables", "who owes", "outstanding payment",
        "paisa baki", "paisa baaki", "payment due hai", "kis customer ka payment",
        "kis party ka paisa", "top overdue", "udhaar", "udhar",
        "realized margin", "realised margin", "realized revenue", "realised revenue",
        "sales invoice", "sales invoices", "invoice list", "all invoices", "show invoices",
    ]):
        if not can_view_invoices:
            return _invoice_permission_denied(question)
        parties = facts.overdue_parties()
        chart = (
            _bar_chart_visual(
                "Overdue by customer",
                [
                    {
                        "label": party.customer_name,
                        "value": round(party.overdue_amount, 2),
                        "secondary": f"{party.oldest_days}d oldest",
                        "tone": "danger" if party.oldest_days >= 30 else "warning",
                    }
                    for party in parties
                ],
                format_kind="currency",
            )
            if parties
            else None
        )
        return DeterministicAnswer(
            _overdue_collections(facts, question),
            kind="report" if parties else "prose",
            visual=chart,
        )

    if _any(q, [
        "dead stock", "deadstock", "not selling", "slow moving", "slow-moving",
        "isn't selling", "hasn't sold", "has not sold", "haven't sold",
        "stagnant", "obsolete stock", "no movement",
        "nahi bik raha", "nahin bik", "nahi bika", "nahin bika", "nahi bike",
        "dead stock dikhao", "slow movers",
    ]):
        window = parse_day_window(question, DEAD_STOCK_DEFAULT_DAYS)
        items = facts.dead_stock_in_window(window) if facts.history_is_reliable else []
        chart = (
            _bar_chart_visual(
                "Capital tied up (dead stock)",
                [
                    {
                        "label": p.name,
                        "value": round(p.cost_value, 2),
                        "secondary": f"{p.quantity} units",
                        "tone": "warning",
                    }
                    for p in sorted(items, key=lambda p: -p.cost_value)
                    if p.cost_value > 0
                ],
                format_kind="currency",
            )
            if facts.history_is_reliable and len(items) >= 2
            else None
        )
        return DeterministicAnswer(
            _dead_stock(facts, question),
            kind="no_history" if not facts.history_is_reliable else "report",
            items=item_rows(items) if facts.history_is_reliable else None,
            visual=chart,
        )

    if _any(q, [
        "low-margin", "low margin", "margin killer", "margin killers",
        "thin margin", "kam margin", "low margin items", "margin killers dikhao",
    ]):
        items = facts.low_margin_products()
        chart = (
            _bar_chart_visual(
                "Lowest margins (%)",
                [
                    {
                        "label": p.name,
                        "value": round((p.unit_margin / p.selling_price) * 100.0, 1),
                        "secondary": f"margin {_money(p.unit_margin)}",
                        "tone": "danger" if (p.unit_margin / p.selling_price) * 100.0 < 10 else "warning",
                    }
                    for p in items
                    if p.selling_price > 0
                ],
                unit="%",
            )
            if len(items) >= 2
            else None
        )
        return DeterministicAnswer(
            _low_margin(facts, question),
            kind="report" if items else "prose",
            items=item_rows(items) if items else None,
            visual=chart,
        )

    if _any(q, ["overstock", "over stock", "too much stock", "excess stock", "excess inventory"]):
        over = sorted(facts.overstocked, key=lambda p: -p.days_of_supply)
        chart = (
            _bar_chart_visual(
                "Days of cover (overstocked)",
                [
                    {
                        "label": p.name,
                        "value": round(p.days_of_supply, 0),
                        "secondary": f"{p.quantity} units",
                        "tone": "warning",
                    }
                    for p in over
                    if p.days_of_supply < 999
                ],
                unit="d",
                format_kind="days",
            )
            if over
            else None
        )
        return DeterministicAnswer(_overstocked(facts), visual=chart)

    if _any(q, [
        "runs out", "run out", "stockout risk", "stock out first", "days of cover",
        "days of supply", "when will i run out", "runway", "how long will",
    ]):
        moving = sorted(
            [p for p in facts.products if p.daily_burn_rate > 0 and p.days_of_supply < 999],
            key=lambda p: p.days_of_supply,
        )
        chart = (
            _bar_chart_visual(
                "Days left (first to finish on top)",
                [
                    {
                        "label": p.name,
                        "value": round(p.days_of_supply, 0),
                        "secondary": f"lead {p.lead_time_days}d",
                        "tone": (
                            "danger"
                            if p.days_of_supply <= p.lead_time_days
                            else ("warning" if p.days_of_supply < 14 else "primary")
                        ),
                    }
                    for p in moving
                ],
                unit="d",
                format_kind="days",
            )
            if moving
            else None
        )
        return DeterministicAnswer(_runs_out_first(facts), visual=chart)

    if _any(q, [
        "best seller", "best selling", "top seller", "fastest moving",
        "most sold", "top movers", "what sells", "selling well", "selling the most",
        "sells the most", "selling most", "what is selling", "what's selling",
        "sabse tez", "kya bik raha", "best sellers dikhao", "tez bikne",
    ]):
        nums = re.findall(r"\b(\d+)\b", q)
        limit = min(int(nums[0]), 10) if nums else 8
        moving = sorted(
            [p for p in facts.products if p.units_out_window > 0],
            key=lambda p: -p.units_out_window,
        )
        chart = (
            _bar_chart_visual(
                f"Top movers ({facts.window_days}d)",
                [
                    {
                        "label": p.name,
                        "value": p.units_out_window,
                        "secondary": f"{p.daily_burn_rate:.1f}/d",
                        "tone": "success",
                    }
                    for p in moving
                ],
                unit="sold",
                limit=limit,
            )
            if moving
            else None
        )
        return DeterministicAnswer(_best_sellers(facts, q), visual=chart)

    if _any(q, [
        "expir", "expiry", "expire", "expiring", "expiry date",
        "expiry wale", "khatam hone wale", "expiry soon",
    ]):
        answer_text = _expiry(facts, question)
        soon = facts.expiring_soon(parse_day_window(question, EXPIRY_SOON_DAYS))
        grounded = []
        for b in soon:
            product = facts.by_id(b.product_id) if b.product_id else None
            if product is None and b.product_name:
                product = next(
                    (p for p in facts.products if p.name == b.product_name), None
                )
            if product is None:
                continue
            grounded.append(
                {
                    "id": product.id,
                    "barcode": product.barcode,
                    "name": product.name,
                    "stock": b.quantity,
                    "available": b.quantity,
                    "threshold": 0,
                    "category": product.category,
                    "unit": product.unit,
                    "suggested_reorder_qty": 0,
                    "days_of_cover": None,
                    "expiry_days": b.days_until_expiry(),
                    "batch_number": b.batch_number,
                    "batch_qty": b.quantity,
                    "health": "expiring",
                }
            )
        return DeterministicAnswer(
            answer_text, kind="report" if soon else "prose", items=grounded or None
        )

    if _any(q, [
        "low stock", "out of stock", "stock alert", "stockout list",
        "running low", "below threshold",
        "kam stock", "stock kam", "low stock dikhao", "kya low stock",
        "khatam ho gaya", "stock khatam", "kya khatam", "finished",
    ]):
        combined = _short_items(facts, q)
        chart = (
            _bar_chart_visual(
                "Stock now and the low limit",
                [
                    {
                        "label": p.name,
                        "value": p.quantity,
                        "target": p.min_threshold,
                        "secondary": f"min {p.min_threshold}",
                        "tone": "danger" if p.is_out_of_stock else "warning",
                    }
                    for p in combined
                ],
                unit="units",
            )
            if len(combined) >= 2
            else None
        )
        return DeterministicAnswer(
            _low_stock(facts, question),
            items=item_rows(combined),
            visual=chart,
        )

    if _any(q, [
        "total value", "stock value", "value of my stock", "value of stock",
        "inventory value", "inventory worth", "how much worth",
        "stock worth", "portfolio value", "total cost", "valuation",
        "capital tied", "worth right now", "how much is my stock",
        "how much is my inventory", "shop worth", "store worth",
    ]):
        s = facts.summary(include_invoices=can_view_invoices)
        metrics: List[Dict[str, Any]] = [
            {"label": "Retail value", "value": round(s["total_inventory_value"], 2), "format": "currency", "tone": "primary"},
            {"label": "What it cost you", "value": round(s["total_cost_value"], 2), "format": "currency", "tone": "neutral"},
            {"label": "Profit if all is sold", "value": round(s["unrealized_margin"], 2), "format": "currency", "tone": "success" if s["unrealized_margin"] >= 0 else "danger"},
        ]
        if can_view_invoices:
            metrics.append({"label": "Profit made so far", "value": round(s.get("realized_margin", 0.0), 2), "format": "currency", "tone": "success" if s.get("realized_margin", 0.0) >= 0 else "danger"})
        if facts.history_is_reliable:
            metrics.append({"label": "Dead stock cost", "value": round(s["dead_stock_value"], 2), "format": "currency", "tone": "warning" if s["dead_stock_count"] > 0 else "neutral"})
        return DeterministicAnswer(
            _valuation(facts, can_view_invoices=can_view_invoices),
            visual=_metrics_visual("What your stock is worth", metrics, subtitle=f"{s['total_products']} products"),
        )

    if _any(q, [
        "margin anomal", "bad margin", "negative margin", "zero cost",
        "cost is zero", "selling below cost", "margins dikhao",
    ]) or (q.strip() in {"margins", "margin report", "show margins"}):
        return DeterministicAnswer(
            _margin_anomalies(facts),
            items=item_rows(facts.margin_anomalies),
        )

    if _any(q, [
        "grow my business", "grow business", "growth strategy", "boost sales",
        "increase revenue", "grow revenue", "help me grow", "growth plan",
        "what should i do", "what do you suggest", "any advice", "give me advice",
        "advise me", "what would you do", "your suggestion", "suggest something",
        "where should i start", "what next", "help me improve", "anything wrong",
        "improve my business", "make more money", "more profit",
        "business kaise", "business badha", "dhandha", "sale badha", "bikri badha", "munafa badha", "kya karun",
        "kya karna chahiye", "zyada kamai", "kamai badha",
    ]):
        return DeterministicAnswer(
            _growth_plan(facts, repeat=conversation.said_before(history, "growth")),
            kind='report',
        )

    if _any(q, [
        "how is my inventory configured", "how is my inventory set up",
        "how is it configured", "how is this configured", "my setup",
        "workspace setup", "inventory setup", "how is my stock organised",
        "how is my stock organized", "what locations", "which locations",
        "my locations", "what categories", "which categories", "my categories",
        "what units", "which suppliers", "what suppliers", "my suppliers",
        "what data do you have", "what do you know about my inventory",
        "how do you decide", "how do you calculate", "what counts as low stock",
        "configuration",
    ]):
        return DeterministicAnswer(_setup_overview(facts), kind='report')

    if _any(q, [
        "summary", "snapshot", "stats", "metrics", "overview", "dashboard",
        "stock snapshot", "stock dikhao", "haal batao",
    ]) or q.strip(" .?!") in _WHOLE_SHOP:
        return DeterministicAnswer(
            _summary(facts),
            include_stats=True,
            visual=_snapshot_metrics(facts, can_view_invoices=can_view_invoices),
        )

    if _any(q, [
        "show all", "all products", "product list", "inventory list", "full list",
        "list everything", "show inventory", "all items", "list products",
    ]):
        return DeterministicAnswer(_all_products(facts))

    if re.search(r"\b(top|highest|most)\b.*\b(stock|stocked|inventory|items|products)\b", q):
        nums = re.findall(r"\b(\d+)\b", q)
        n = min(int(nums[0]), 25) if nums else 5
        top_items = sorted(facts.products, key=lambda p: -p.quantity)[:n]
        chart = (
            _bar_chart_visual(
                f"Top {len(top_items)} by stock level",
                [
                    {
                        "label": p.name,
                        "value": p.quantity,
                        "secondary": p.category or None,
                        "tone": "primary",
                    }
                    for p in top_items
                ],
                unit="units",
                limit=min(n, 10),
            )
            if top_items
            else None
        )
        return DeterministicAnswer(_top_by_stock(facts, q), visual=chart)

    wants_price = bool(_PRICE_RE.search(q))
    wants_margin = bool(_MARGIN_RE.search(q))

    # Single-product lookup, resolved properly rather than by substring.
    match = _LOOKUP_RE.search(q)
    phrase = match.group(1).strip().rstrip("?. ") if match else ""
    if not phrase:
        hi = _HINGLISH_LOOKUP_RE.search(q)
        if hi:
            phrase = next((g.strip().rstrip("?. ") for g in hi.groups() if g), "")
    if not phrase and (wants_price or wants_margin):
        # "Fresh Apples price" / rewritten pronoun follow-ups.
        resolution = resolver_for(facts).resolve(question)
        if resolution.status == "resolved":
            product = resolution.product
            text = _product_margin(product) if wants_margin else _product_price(product)
            return DeterministicAnswer(
                text, kind="product_detail", visual=_product_visual(product)
            )
        if resolution.status == "ambiguous":
            return DeterministicAnswer(
                resolution.clarification(), resolution.options()
            )
        focused = memory.focus_product(facts) if memory is not None else None
        if focused is not None:
            text = _product_margin(focused) if wants_margin else _product_price(focused)
            return DeterministicAnswer(
                text, kind="product_detail", visual=_product_visual(focused)
            )

    if phrase:
        resolution = resolver_for(facts).resolve(phrase)
        if resolution.status == "resolved":
            product = resolution.product
            if wants_margin:
                return DeterministicAnswer(
                    _product_margin(product),
                    kind="product_detail",
                    visual=_product_visual(product),
                )
            if wants_price:
                return DeterministicAnswer(
                    _product_price(product),
                    kind="product_detail",
                    visual=_product_visual(product),
                )
            return DeterministicAnswer(
                _product_detail(product, facts),
                kind="product_detail",
                visual=_product_visual(product),
            )
        if resolution.status == "ambiguous":
            # Hand the candidates back so the client can offer them as
            # tappable chips rather than making the user retype a name.
            return DeterministicAnswer(
                resolution.clarification(), resolution.options()
            )

    # Bare barcode tap (e.g., picking a "Which one?" disambiguation chip).
    if re.fullmatch(r"[a-z0-9\-_]{3,40}", q) and any(c.isdigit() for c in q):
        exact = next(
            (p for p in facts.products if (p.barcode or "").lower() == q or (p.id or "").lower() == q),
            None,
        )
        if exact is not None:
            return DeterministicAnswer(
                _product_detail(exact, facts),
                kind="product_detail",
                visual=_product_visual(exact),
            )

    return None
