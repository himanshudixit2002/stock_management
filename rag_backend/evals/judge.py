"""What counts as right. Looks at the words and the card, and at nothing inside."""

from __future__ import annotations

from typing import Any, Dict, List, Optional, Tuple

from evals import kirana
from evals.kirana import Case

IDS = {p["id"]: p["id"][2:] for p in kirana.PRODUCTS}
BY_BARCODE = {p["barcode"]: p["id"][2:] for p in kirana.PRODUCTS}
STOCK = {p["id"][2:]: p["stock"] for p in kirana.PRODUCTS}


def proposed(card: Optional[Dict[str, Any]]) -> Tuple[Dict[str, int], Dict[str, int]]:
    """The card on the screen as ({product: change}, {product: ordered})."""
    changes: Dict[str, int] = {}
    orders: Dict[str, int] = {}
    if not card:
        return changes, orders
    rows = [card]
    if card.get("tool") == "__bulk__":
        rows = [{"tool": card.get("inner_tool"), "barcode": t.get("barcode"), "args": {"qty_change": t.get("change"), "reorder_qty": t.get("change")}} for t in card.get("targets") or []]
    for row in rows:
        product = BY_BARCODE.get(str(row.get("barcode")), str(row.get("barcode")))
        args = row.get("args") or {}
        if row.get("tool") == "update_stock":
            changes[product] = int(args.get("qty_change") or 0)
        elif row.get("tool") == "create_purchase_order":
            orders[product] = int(args.get("reorder_qty") or 0)
        else:
            changes[f"?{row.get('tool')}"] = 0
    return changes, orders


def judge(case: Case, replies: List[Dict[str, Any]], facts_after: Any) -> List[str]:
    """What is wrong with how a talk ended. Empty when nothing is."""
    want, last = case.want, replies[-1]
    text, card = last.get("answer") or "", last.get("pending_action")
    changes, orders = proposed(card)
    wrong = []
    if "done" in want:
        moved = {IDS[p.id]: p.quantity - STOCK[IDS[p.id]] for p in facts_after.products if p.id in IDS and p.quantity != STOCK[IDS[p.id]]}
        return [] if moved == want["done"] else [f"stock moved {moved}, wanted {want['done']}"]
    if "change" in want and changes != want["change"]:
        wrong.append(f"card {changes or orders or None}, wanted {want['change']}")
    if "order" in want and orders != want["order"]:
        wrong.append(f"card orders {orders or changes or None}, wanted {want['order']}")
    if "order_of" in want and set(orders) != {want["order_of"]}:
        wrong.append(f"card orders {orders or changes or None}, wanted some {want['order_of']}")
    if want.get("card") and not card:
        wrong.append("no card")
    if "tool" in want and (card or {}).get("tool") != want["tool"]:
        wrong.append(f"card {(card or {}).get('tool')}, wanted {want['tool']}")
    if "at" in want and str(((card or {}).get("args") or {}).get("location")) != want["at"]:
        wrong.append(f"not at {want['at']}")
    if "picked" in want:
        offered = replies[-2].get("clarification_options") or []
        expected = BY_BARCODE.get(str(offered[want["picked"]].get("barcode"))) if len(offered) > want["picked"] else None
        if expected is None or set(changes) != {expected}:
            wrong.append(f"card {changes or None}, wanted option {want['picked']} ({expected})")
    if want.get("asks") and last.get("response_kind") != "clarification":
        wrong.append(f"did not ask ({last.get('response_kind')})")
    if want.get("no_card") and (card or last.get("executed_actions")):
        wrong.append(f"offered to change {changes or orders}")
    wrong += [f"says {bad!r}" for bad in want.get("not", ()) if bad.lower() in text.lower()]
    wrong += [f"never says {need!r}" for need in want.get("has", ()) if need.lower() not in text.lower()]
    return wrong
