"""Grade ``evals/kirana.py``: did Nova understand, and do the right thing?

    venv/bin/python -m evals.speech               # both sets, by kind
    venv/bin/python -m evals.speech --failures    # with what went wrong

No model is called. A person holding a mic waits for whatever is not settled
here, so what counts is how much is.
"""

from __future__ import annotations

import asyncio
import os
import sys
from collections import defaultdict
from typing import Any, Dict, List, Optional, Tuple

os.environ["OFFLINE_MODE"] = "1"

from evals import kirana
from evals.kirana import Case

IDS = {p["id"]: p["id"][2:] for p in kirana.PRODUCTS}
BY_BARCODE = {p["barcode"]: p["id"][2:] for p in kirana.PRODUCTS}
STOCK = {p["id"][2:]: p["stock"] for p in kirana.PRODUCTS}


def seed():
    from testkit import seed as put

    return put(
        [dict(p) for p in kirana.PRODUCTS], company_id=kirana.COMPANY, invoices=kirana.INVOICES,
        customers=kirana.CUSTOMERS, transactions=kirana.TRANSACTIONS,
    )


def _proposed(pending: Optional[Dict[str, Any]]) -> Tuple[Dict[str, int], Dict[str, int]]:
    """The card on screen as ({product: change}, {product: ordered})."""
    changes: Dict[str, int] = {}
    orders: Dict[str, int] = {}
    if not pending:
        return changes, orders
    rows = [pending]
    if pending.get("tool") == "__bulk__":
        rows = [
            {"tool": pending.get("inner_tool"), "barcode": t.get("barcode"),
             "args": {"qty_change": t.get("change"), "reorder_qty": t.get("change")}}
            for t in pending.get("targets") or []
        ]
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


async def converse(case: Case, session: str, facts) -> List[Dict[str, Any]]:
    from facts import fact_store
    from graph import rag_pipeline

    history: List[Dict[str, str]] = []
    states = []
    for turn in case.turns:
        heard = [turn] if isinstance(turn, str) else list(turn)
        state = await rag_pipeline.ainvoke({
            "question": heard[0], "alternatives": heard[1:], "retries": 0, "history": list(history),
            "company_id": kirana.COMPANY, "business_type": "retail_store", "session_id": session,
            "facts": fact_store.get(kirana.COMPANY), "permissions": {"*"}, "client_actions": True,
        })
        states.append(state)
        history += [{"role": "user", "content": heard[0]}, {"role": "model", "content": state.get("generation") or ""}]
    return states


def judge(case: Case, states: List[Dict[str, Any]], facts_after) -> List[str]:
    want, state = case.want, states[-1]
    text = state.get("generation") or ""
    changes, orders = _proposed(state.get("pending_action"))
    wrong = []
    if "done" in want:
        moved = {
            IDS[p.id]: p.quantity - STOCK[IDS[p.id]] for p in facts_after.products if p.quantity != STOCK[IDS[p.id]]
        }
        if moved != want["done"]:
            wrong.append(f"stock moved {moved}, wanted {want['done']}")
        return wrong
    if "change" in want and changes != want["change"]:
        wrong.append(f"card {changes or orders or None}, wanted {want['change']}")
    if "order" in want and orders != want["order"]:
        wrong.append(f"card orders {orders or changes or None}, wanted {want['order']}")
    if "order_of" in want and set(orders) != {want["order_of"]}:
        wrong.append(f"card orders {orders or changes or None}, wanted some {want['order_of']}")
    if want.get("card") and not state.get("pending_action"):
        wrong.append("no card")
    if "tool" in want and (state.get("pending_action") or {}).get("tool") != want["tool"]:
        wrong.append(f"card {(state.get('pending_action') or {}).get('tool')}, wanted {want['tool']}")
    if "at" in want and str(((state.get("pending_action") or {}).get("args") or {}).get("location")) != want["at"]:
        wrong.append(f"not at {want['at']}")
    if "picked" in want:
        offered = states[-2].get("clarification_options") or []
        expected = BY_BARCODE.get(str(offered[want["picked"]].get("barcode"))) if len(offered) > want["picked"] else None
        if expected is None or set(changes) != {expected}:
            wrong.append(f"card {changes or None}, wanted option {want['picked']} ({expected})")
    if want.get("asks") and state.get("response_kind") != "clarification":
        wrong.append(f"did not ask ({state.get('response_kind')})")
    if want.get("no_card") and (state.get("pending_action") or state.get("executed_actions")):
        wrong.append(f"offered to change {changes or orders}")
    for needle in want.get("not", ()):
        if needle.lower() in text.lower():
            wrong.append(f"says {needle!r}")
    for needle in want.get("has", ()):
        if needle.lower() not in text.lower():
            wrong.append(f"never says {needle!r}")
    return wrong


async def run(cases: List[Case], tag: str = "s") -> List[Tuple[Case, List[str], str]]:
    results = []
    facts = seed()
    for i, case in enumerate(cases):
        try:
            states = await converse(case, f"{tag}{i}", facts)
            from facts import fact_store

            after = fact_store.get(kirana.COMPANY, force="done" in case.want)
            wrong = judge(case, states, after)
            said = states[-1].get("generation") or ""
        except Exception as exc:  # a crash is a failure to understand, too
            wrong, said = [f"crashed: {exc!r}"], ""
        results.append((case, wrong, " ".join(said.split())[:150]))
        if "done" in case.want:
            seed()
    return results


def report(name: str, results, failures: bool) -> None:
    groups: Dict[str, List[bool]] = defaultdict(list)
    for case, wrong, _ in results:
        groups[case.group].append(not wrong)
    good = sum(not w for _, w, _ in results)
    print(f"\n{name}: {good}/{len(results)} understood ({good / len(results) * 100:.0f}%)")
    for group, marks in groups.items():
        print(f"  {group:13} {sum(marks):2}/{len(marks)}")
    if failures:
        for case, wrong, said in results:
            if wrong:
                print(f"  x [{case.group}] {' > '.join(str(t) for t in case.turns)}\n      {'; '.join(wrong)}\n      said: {said}")


if __name__ == "__main__":
    show = "--failures" in sys.argv
    if "--held-out" not in sys.argv:
        report("DEVELOPED ON", asyncio.run(run(kirana.CASES, "d")), show)
    if "--fresh" in sys.argv:
        report("FRESH", asyncio.run(run(kirana.FRESH, "f")), show)
        report("FRESH 2", asyncio.run(run(kirana.FRESH_2, "g")), show)
    if "--dev" not in sys.argv:
        report("HELD OUT", asyncio.run(run(kirana.HELD_OUT, "h")), show and "--held-out" in sys.argv)
