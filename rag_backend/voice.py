from typing import Any, Dict, Optional

from facts import fact_store
from resolver import _is_quantity, resolve_product, tokenize
import writes

_ACTION_WORDS = {
    "deduct", "remove", "damaged", "sold", "subtract", "minus", "reduce",
    "add", "received", "restock", "increment", "plus",
    "audit", "count", "physical",
}


def _extract_qty(text_lower: str) -> Optional[int]:
    """Return the first numeric token marked as a quantity, ignoring barcodes/sizes."""
    tokens = tokenize(text_lower)
    for i, tok in enumerate(tokens):
        if tok.isdigit() and (_is_quantity(tokens, i) or (i > 0 and tokens[i - 1] in _ACTION_WORDS)):
            return int(tok)
    return None


def process_voice_command(speech_text: str, company_id: str) -> Dict[str, Any]:
    """
    Parses spoken natural language commands (e.g. 'Deduct 15 units of Fresh Apples damaged')
    and executes atomic stock mutations with audio confirmation feedback.
    """
    speech_text_lower = speech_text.lower()
    tokens = set(tokenize(speech_text_lower))

    is_deduct = bool(tokens & {"deduct", "remove", "damaged", "sold", "subtract", "minus", "reduce"})
    is_add = bool(tokens & {"add", "received", "restock", "increment", "plus"})
    is_audit = bool(tokens & {"audit", "count", "physical"})

    if not (is_audit or is_deduct or is_add):
        return {
            "status": "error",
            "audio_response_text": (
                "I didn't hear an action. Say add, deduct, or audit followed by "
                "the quantity and product name."
            ),
            "execution_result": None,
        }

    qty = _extract_qty(speech_text_lower)
    if qty is None or (not is_audit and qty <= 0):
        return {
            "status": "error",
            "audio_response_text": "Please include the quantity to change.",
            "execution_result": None,
        }

    # Load facts and resolve product
    facts = fact_store.get(company_id)
    resolution = resolve_product(speech_text_lower, facts)

    if resolution.status == "not_found":
        return {
            "status": "error",
            "audio_response_text": f"Could not find any inventory item matching '{speech_text}'.",
            "execution_result": None
        }
    
    if resolution.status == "ambiguous":
        # Voice ambiguous match
        candidates_text = " or ".join([c.name for c in resolution.candidates[:2]])
        return {
            "status": "ambiguous",
            "audio_response_text": f"Did you mean {candidates_text}?",
            "execution_result": None
        }
        
    target_prod = resolution.product

    if is_audit and target_prod:
        res = writes.audit_inventory(target_prod, qty, f"Voice AI Audit: {speech_text}", company_id=company_id)
        if res.get("success", False):
            audio_text = f"Voice Audit Completed: {target_prod.name} stock updated to {qty} units."
            status = "success"
        else:
            audio_text = f"Could not audit {target_prod.name}: {res.get('error', 'Audit failed')}."
            status = "error"
        return {
            "status": status,
            "action": "voice_audit",
            "audio_response_text": audio_text,
            "execution_result": res
        }
    elif is_deduct and target_prod:
        res = writes.update_stock(target_prod, -qty, f"Voice AI Deduction: {speech_text}", company_id=company_id)
        if res.get("success", False):
            new_stk = res.get("new_stock", 0)
            audio_text = f"Updated: Deducted {qty} units of {target_prod.name}. Remaining stock: {new_stk}."
            status = "success"
        else:
            audio_text = f"Could not deduct {qty} units of {target_prod.name}: {res.get('error', 'Insufficient stock')}."
            status = "error"
        return {
            "status": status,
            "action": "voice_deduct",
            "audio_response_text": audio_text,
            "execution_result": res
        }
    elif is_add and target_prod:
        res = writes.update_stock(target_prod, qty, f"Voice AI Addition: {speech_text}", company_id=company_id)
        if res.get("success", False):
            new_stk = res.get("new_stock", 0)
            audio_text = f"Updated: Added {qty} units to {target_prod.name}. Total stock: {new_stk}."
            status = "success"
        else:
            audio_text = f"Could not add {qty} units to {target_prod.name}: {res.get('error', 'Update failed')}."
            status = "error"
        return {
            "status": status,
            "action": "voice_add",
            "audio_response_text": audio_text,
            "execution_result": res
        }

    return {
        "status": "ERROR",
        "audio_response_text": f"Could not match product in speech command: '{speech_text}'. Please specify product name.",
        "execution_result": None
    }
