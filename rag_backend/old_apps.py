"""What apps from before 1.0.42 still ask for.

Their Home page sent the whole product list here each time it was opened, and then
asked four questions about it. Newer apps work all of that out on the phone. These
answer the old ones from the shop's records, so that their page stays as it was.

The log says who still comes (``event="old_app"``). When nobody does, delete this file
and its line in ``main.py``.
"""

from __future__ import annotations

import asyncio
from typing import Any, Dict, List

from fastapi import APIRouter, Depends

import auth
import language
import log
import money
import who
from answers import days_text, num, rupees
from facts import InventoryFacts, fact_store

router = APIRouter()


async def _facts(principal: auth.Principal, what: str) -> InventoryFacts:
    log.note("old_app", what=what, shop=log.shop(principal.company_id))
    facts = await asyncio.to_thread(fact_store.get, principal.company_id)
    money.use(facts.currency)
    language.use("english")
    who.use(principal.granted())
    return facts.for_asker()


@router.post("/api/inventory/sync")
async def sync(_: str = Depends(auth.verified_company_id)) -> Dict[str, Any]:
    """The product list, which nobody needs: the shop is read from its own records."""
    return {"status": "success", "message": "Not needed any more."}


@router.get("/api/agent/autopilot")
async def to_buy(principal: auth.Principal = Depends(auth.verified_principal)) -> Dict[str, Any]:
    facts = await _facts(principal, "to_buy")
    return {"status": "success", "recommendations": [
        {
            "barcode": p.barcode, "product_name": p.name, "current_stock": p.quantity, "min_threshold": p.min_threshold,
            "weekly_sales_velocity": round(p.daily_burn_rate * 7) if p.daily_burn_rate * 7 >= 1 else round(p.daily_burn_rate * 7, 1),
            "suggested_reorder_qty": p.suggested_reorder_qty, "urgency": "HIGH" if p.quantity <= 0 else "MEDIUM",
        }
        for p in facts.needs_reorder
    ]}


@router.get("/api/agent/forecast")
async def lasts(principal: auth.Principal = Depends(auth.verified_principal)) -> Dict[str, Any]:
    facts = await _facts(principal, "forecast")
    return {"status": "success", "forecasts": [
        {
            "barcode": p.barcode, "product_name": p.name, "current_stock": p.quantity, "projected_30d_demand": round(p.daily_burn_rate * 30),
            "days_until_stockout": round(p.days_of_supply, 1),
        }
        for p in sorted(facts.products, key=lambda p: p.days_of_supply) if p.sells
    ]}


@router.get("/api/agent/anomalies")
async def unusual(principal: auth.Principal = Depends(auth.verified_principal)) -> Dict[str, Any]:
    facts = await _facts(principal, "unusual")
    found: List[Dict[str, Any]] = []
    for p in facts.products:
        if p.quantity <= 0 and p.sells:
            week = p.daily_burn_rate * 7
            text, severity = f"Finished. You sell about {num(round(week))} a week." if week >= 1 else "Finished, and people buy it.", "CRITICAL"
        elif p.margin_pct is not None and p.unit_margin < 0 and p.quantity > 0:
            text, severity = "You sell it for less than you pay for it.", "HIGH"
        elif p.needs_reorder and p.sells and p.days_of_supply <= max(1, p.lead_time_days):
            text, severity = f"Lasts {days_text(p.days_of_supply)}. The supplier needs {days_text(max(1, p.lead_time_days))}.", "HIGH"
        elif p.health == "dead_stock" and (p.cost_value > 0 or not who.may(*who.COSTS)) and facts.history_is_reliable:
            text, severity = "Nobody buys it." + (f" {rupees(p.cost_value)} is stuck in it." if p.cost_value > 0 else ""), "MEDIUM"
        else:
            continue
        found.append({"product_name": p.name, "barcode": p.barcode, "severity": severity, "description": text})
    found.sort(key=lambda row: ("CRITICAL", "HIGH", "MEDIUM").index(row["severity"]))
    return {"status": "success", "anomalies": found}


@router.get("/api/agent/location_balance")
async def to_move(principal: auth.Principal = Depends(auth.verified_principal)) -> Dict[str, Any]:
    facts = await _facts(principal, "to_move")
    found = []
    for p in facts.products:
        here = {k: v for k, v in p.location_quantities.items() if k}
        if len(here) < 2 or not p.sells:
            continue
        full, empty = max(here, key=lambda k: here[k]), min(here, key=lambda k: here[k])
        if here[full] >= 2 * max(p.min_threshold, 1) and here[empty] <= p.min_threshold:
            found.append({"barcode": p.barcode, "product_name": p.name, "from_location": full, "to_location": empty, "suggested_transfer_qty": max(1, (here[full] - here[empty]) // 2)})
    return {"status": "success", "transfer_suggestions": found}


@router.post("/api/agent/voice_command")
async def voice_command(company_id: str = Depends(auth.verified_company_id)) -> Dict[str, Any]:
    """Changed stock at once, without showing what it had understood. It does not any more."""
    log.note("old_app", what="voice_command", shop=log.shop(company_id))
    return {"status": "error", "success": False, "audio_response_text": "Please ask Nova in the chat. She shows you what will change, and waits for your yes."}
