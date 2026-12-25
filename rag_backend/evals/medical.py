"""Anand Medical and General Store: a made-up shop, and 177 questions to it.

The questions were written by somebody who had not seen how Nova works, only what is in
this shop, in ten languages and in the way people type on a phone. The answers they are
held to come from ``truth``, which works the figures out by itself and shares no code
with the server.

They were a sealed test once: the assistant before December 2026 got 70 of the 108 that
nobody had tuned on, and the one after it 101. They have been read since, so now they
only guard against going back.
"""

from __future__ import annotations

import json
import os
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional, Tuple

from evals.kirana import Case

COMPANY = "medical_eval"
_IST = timezone(timedelta(hours=5, minutes=30))
_NOW = datetime.now(_IST).replace(hour=11, minute=0, second=0, microsecond=0)


def _day(days: int, hour: int = 12) -> str:
    return (_NOW + timedelta(days=days)).replace(hour=hour).astimezone(timezone.utc).isoformat()


# id, name, stock, limit, category, buying price, selling price, supplier, shelves
P = [
 ("dolo", "Dolo 650 Tablet", 240, 100, "Tablets", 22, 30, "Mehta Pharma", {"Counter": 240}),
 ("crocin", "Crocin Advance Tablet", 35, 60, "Tablets", 14, 20, "Mehta Pharma", {"Counter": 35}),
 ("azee", "Azithral 500 Tablet", 18, 20, "Tablets", 88, 119, "Mehta Pharma", {"Counter": 18}),
 ("pan40", "Pan 40 Tablet", 90, 40, "Tablets", 110, 155, "Sai Distributors", {"Counter": 90}),
 ("shelcal", "Shelcal 500 Tablet", 0, 15, "Tablets", 98, 131, "Sai Distributors", {}),
 ("benadryl", "Benadryl Cough Syrup 100ml", 22, 12, "Syrups", 105, 142, "Mehta Pharma", {"Back Room": 22}),
 ("ascoril", "Ascoril LS Syrup 100ml", 6, 10, "Syrups", 92, 126, "Sai Distributors", {"Counter": 6}),
 ("digene", "Digene Gel Mint 200ml", 14, 8, "Syrups", 112, 149, "Sai Distributors", {"Counter": 14}),
 ("volini", "Volini Gel 30g", 25, 10, "Creams", 95, 135, "Mehta Pharma", {"Counter": 25}),
 ("betadine", "Betadine Ointment 20g", 9, 12, "Creams", 48, 66, "Mehta Pharma", {"Counter": 9}),
 ("boroline", "Boroline Cream 20g", 60, 15, "Creams", 34, 45, "Sai Distributors", {"Counter": 20, "Back Room": 40}),
 ("pampers", "Pampers Pants Medium 20s", 11, 8, "Baby Care", 290, 349, "Gupta Traders", {"Back Room": 11}),
 ("cerelac", "Cerelac Wheat Apple 300g", 4, 6, "Baby Care", 215, 255, "Gupta Traders", {"Counter": 4}),
 ("johnson", "Johnson Baby Powder 200g", 40, 10, "Baby Care", 130, 172, "Gupta Traders", {"Back Room": 40}),
 ("glucond", "Glucon D Orange 500g", 16, 10, "General", 120, 148, "Gupta Traders", {"Counter": 16}),
 ("sanitizer", "Lifebuoy Hand Sanitizer 50ml", 130, 20, "General", 19, 25, "Gupta Traders", {"Back Room": 130}),
 ("mask", "Surgical Mask Pack of 50", 75, 10, "General", 62, 60, "Gupta Traders", {"Back Room": 75}),
 ("thermo", "Digital Thermometer", 7, 5, "General", 118, 199, "Sai Distributors", {"Counter": 7}),
]
PRICE = {p[0]: p[6] for p in P}
COST = {p[0]: p[5] for p in P}
NAME = {p[0]: p[1] for p in P}
CUSTOMERS = {"c1": "Dr Sharma Clinic", "c2": "Ramesh Patil", "c3": "Sunita Devi", "c4": "City Nursing Home"}
# (days ago, customer or None for a counter sale, [(product, qty)], paid?) and when a credit bill is due
SALES = [
 (0, None, [("dolo", 6), ("crocin", 2)], True), (0, "c2", [("volini", 1), ("dolo", 2)], True),
 (1, None, [("dolo", 10), ("benadryl", 2)], True), (1, "c4", [("azee", 5), ("pan40", 6)], False), (1, None, [("crocin", 5)], True),
 (2, None, [("dolo", 8), ("glucond", 2)], True), (3, "c3", [("cerelac", 2), ("pampers", 1)], False), (4, None, [("dolo", 12), ("digene", 1)], True),
 (5, "c1", [("azee", 6), ("dolo", 20), ("betadine", 3)], False), (6, None, [("pan40", 4), ("crocin", 6)], True),
 (8, None, [("dolo", 15), ("volini", 2)], True), (9, "c4", [("pan40", 10), ("shelcal", 5)], False), (10, None, [("ascoril", 3), ("benadryl", 2)], True),
 (12, "c2", [("thermo", 1), ("crocin", 4)], True), (13, None, [("dolo", 14), ("glucond", 1)], True), (15, "c1", [("dolo", 25), ("azee", 4)], False),
 (18, None, [("dolo", 11), ("pan40", 5), ("digene", 2)], True), (21, "c3", [("cerelac", 3)], True), (24, None, [("dolo", 16), ("crocin", 8)], True),
 (27, "c4", [("pan40", 12), ("azee", 6), ("volini", 3)], True), (33, None, [("dolo", 20), ("benadryl", 4)], True), (41, None, [("pan40", 9), ("dolo", 18)], True),
 (52, "c1", [("azee", 5), ("dolo", 22)], True), (66, None, [("shelcal", 7), ("dolo", 19)], True), (78, None, [("betadine", 4), ("crocin", 9)], True),
]
DUE = {1: 6, 3: 4, 5: -1, 9: -2, 15: -9}      # days from today, by "days ago" of the unpaid bill
BATCHES = [("benadryl", "BN-41", 12, 10), ("benadryl", "BN-55", 200, 12), ("cerelac", "CR-7", 25, 4), ("digene", "DG-2", -8, 3), ("digene", "DG-9", 160, 11), ("glucond", "GD-1", 45, 16), ("dolo", "DL-90", 400, 240)]


def products() -> List[Dict[str, Any]]:
    return [
        {
            "id": f"m_{pid}", "barcode": f"MED{pid.upper()}", "name": name, "stock": stock, "min_threshold": low, "category": category,
            "cost_price": cost, "selling_price": price, "vendor_id": "v_" + supplier.split()[0].lower(), "vendor_name": supplier,
            "location": next(iter(shelves), "Counter"), "location_quantities": shelves,
        }
        for pid, name, stock, low, category, cost, price, supplier, shelves in P
    ]


def _hour(n: int, ago: int) -> int:
    return 10 + n % 8 if ago else 9


def invoices() -> List[Dict[str, Any]]:
    out = []
    for n, (ago, customer, lines, paid) in enumerate(SALES):
        total = sum(PRICE[p] * q for p, q in lines)
        out.append({
            "id": f"s{n}", "invoiceNumber": f"INV-{300 - n}", "invoiceType": "sales", "status": "paid" if paid else "sent",
            "customerId": customer or "", "customerName": CUSTOMERS.get(customer or "", "Walk-in"), "grandTotal": total,
            "amountPaid": total if paid else 0, "dueDate": _day(-ago) if paid else _day(DUE.get(ago, 0)), "invoiceDate": _day(-ago, _hour(n, ago)),
            "taxEnabled": False,
            "items": [{"productId": f"m_{p}", "productName": NAME[p], "quantity": q, "unitPrice": PRICE[p], "unitCostAtSale": COST[p]} for p, q in lines],
        })
    return out


def transactions() -> List[Dict[str, Any]]:
    return [
        {"id": f"t{n}_{i}", "productId": f"m_{p}", "type": "stock_out", "quantity": q, "reason": f"INV #INV-{300 - n}", "date": _day(-ago, _hour(n, ago))}
        for n, (ago, _, lines, _) in enumerate(SALES) for i, (p, q) in enumerate(lines)
    ]


def batches() -> List[Dict[str, Any]]:
    return [
        {"id": f"b{i}", "productId": f"m_{p}", "productName": NAME[p], "batchNumber": number, "expiryDate": _day(days), "quantity": q, "status": "active"}
        for i, (p, number, days, q) in enumerate(BATCHES)
    ]


def shop(company_id: str = COMPANY) -> Any:
    from testkit import seed

    people = [{"id": k, "name": v, "phone": f"98765000{k[1:].zfill(2)}"} for k, v in CUSTOMERS.items()]
    return seed(products(), company_id=company_id, batches=batches(), invoices=invoices(), customers=people, transactions=transactions())


def truth() -> Dict[str, Any]:
    """The figures of this shop, worked out from the lists above and nothing else."""
    def sold(first: int, last: int) -> List[Tuple[str, int]]:
        return [line for ago, _, lines, _ in SALES if first <= ago <= last for line in lines]

    def paid(first: int, last: int) -> int:
        return sum(PRICE[p] * q for p, q in sold(first, last))

    def profit(first: int, last: int) -> int:
        return sum((PRICE[p] - COST[p]) * q for p, q in sold(first, last))

    owes = {name: sum(PRICE[p] * q for _, c, lines, done in SALES if c == who and not done for p, q in lines) for who, name in CUSTOMERS.items()}
    return {
        "today": paid(0, 0), "yesterday": paid(1, 1), "last_7_days": paid(0, 6), "last_30_days": paid(0, 29),
        "profit_today": profit(0, 0), "profit_yesterday": profit(1, 1), "profit_last_30_days": profit(0, 29),
        "owes": {name: amount for name, amount in owes.items() if amount}, "owed": sum(owes.values()),
        "worth_selling": sum(p[2] * p[6] for p in P), "worth_buying": sum(p[2] * p[5] for p in P),
        "sold_30_days": {p[1]: sum(q for pid, q in sold(0, 29) if pid == p[0]) for p in P},
    }


# ---------------------------------------------------------------------------
# The questions
# ---------------------------------------------------------------------------

with open(os.path.join(os.path.dirname(__file__), "medical.json"), encoding="utf-8") as _handle:
    CASES: List[Case] = [Case(c["group"], tuple(c["turns"]), c["want"]) for c in json.load(_handle)]
_NAMES = {f"m_{p[0]}": p[1] for p in P} | {f"MED{p[0].upper()}": p[1] for p in P}


def _card(card: Optional[Dict[str, Any]]) -> Optional[Tuple[str, Dict[str, Any], str, Any]]:
    """(kind, {product: number}, party, amount) of what waits for a yes."""
    if not card:
        return None
    tool, args = card.get("tool"), card.get("args") or {}
    named = lambda row: _NAMES.get(row.get("product_id") or "") or _NAMES.get(row.get("barcode") or "") or row.get("name") or ""  # noqa: E731
    if tool == "__bulk__":
        kind = "order" if card.get("inner_tool") == "create_purchase_order" else "stock"
        return kind, {named(t): t.get("change") for t in card.get("targets") or []}, "", None
    return {
        "update_stock": lambda: ("stock", {named(card): args.get("qty_change")}, "", None),
        "create_purchase_order": lambda: ("order", {named(card): args.get("reorder_qty")}, "", None),
        "record_payment": lambda: ("payment", {}, args.get("customer"), args.get("amount")),
        "add_expense": lambda: ("expense", {}, "", args.get("amount")),
        "remind_customer": lambda: ("remind", {}, args.get("customer"), None),
        "change_price": lambda: ("price", {named(c): c.get("to") for c in args.get("changes") or []}, "", None),
        "report_damage": lambda: ("damage", {_NAMES.get(args.get("product_id"), ""): args.get("quantity")}, "", None),
    }.get(str(tool), lambda: (str(tool), {}, "", None))()


def judge(case: Case, replies: List[Dict[str, Any]], _: Any = None) -> List[str]:
    """What is wrong with the last reply. Empty when nothing is."""
    want, last = case.want, replies[-1]
    text, card, wrong = " ".join(last["answer"].lower().replace("*", "").split()), _card(last.get("pending_action")), []
    for need in want.get("has", []):
        if not any(str(way).lower() in text for way in (need if isinstance(need, list) else [need])):
            wrong.append(f"never says {need}")
    wrong += [f"says {bad}" for row in want.get("not", []) for bad in (row if isinstance(row, list) else [row]) if str(bad).lower() in text]
    if want.get("no_card") and card:
        wrong.append(f"offers {card}")
    if want.get("asks") and last.get("response_kind") != "clarification":
        wrong.append("did not ask")
    wanted = want.get("card")
    if not wanted:
        return wrong
    if card is None or card[0] != wanted["kind"]:
        return [*wrong, f"card is {card}, wanted {wanted}"]
    items, numbers = wanted.get("items") or {}, {k: abs(float(v or 0)) if wanted["kind"] == "damage" else float(v or 0) for k, v in card[1].items()}
    if items and numbers != {k: float(v) for k, v in items.items()}:
        wrong.append(f"card {card[1]}, wanted {items}")
    if wanted.get("party") and (card[2] or "").lower() != wanted["party"].lower():
        wrong.append(f"card for {card[2]}")
    if wanted.get("amount") is not None and abs(float(card[3] or 0) - float(wanted["amount"])) > 0.01:
        wrong.append(f"card with {card[3]}")
    return wrong
