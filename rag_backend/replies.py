"""What Nova says when a question is understood and no record answers it.

Whom the shop owes, what a new price would earn, how a thing is done in the app,
and the weather. Each used to be answered with whatever record looked nearest,
which is how "what is the capital of India" became the cost of India Gate rice.
"""

from __future__ import annotations

from collections import defaultdict
from typing import Any, Dict, List, NamedTuple, Optional, Tuple

import concepts
import money
import sales_days
import understanding
from facts import InventoryFacts, _now


class Answer(NamedTuple):
    text: str
    # (label, what tapping it asks)
    next: Tuple[Tuple[str, str], ...] = ()


def _said(hinglish: bool, hindi: str, english: str) -> str:
    return hindi if hinglish else english


def _starters(facts: InventoryFacts, hinglish: bool) -> Tuple[Tuple[str, str], ...]:
    return (
        ("Kya kam hai?", "kya kam hai") if hinglish else ("What's running low?", "show low stock"),
        ("Kya mangwana hai?", "kya order karna hai") if hinglish else ("What should I reorder?", "what should i order"),
        ("Kis se paise lene hain?", "kis se paise lene hain") if hinglish else ("Who owes me?", "who owes me money"),
    )


def not_ours(facts: InventoryFacts, hinglish: bool) -> Answer:
    return Answer(
        _said(
            hinglish,
            "Yeh mujhe nahi pata. Main sirf aapki dukaan ke baare mein bata sakti hoon: stock, bikri, paise.",
            "I do not know that. I only know about your shop: your stock, your sales and your money.",
        ),
        _starters(facts, hinglish),
    )


def payable(facts: InventoryFacts, hinglish: bool, can_view_invoices: bool = True) -> Answer:
    """Whom the shop has to pay, from its unpaid supplier bills."""
    if not can_view_invoices:
        return Answer(_said(
            hinglish,
            "Aap bills nahi dekh sakte. Admin se **View Invoices** chalu karvaiye.",
            "You are not allowed to see bills. Ask an admin to turn on **View Invoices** for you.",
        ))
    owed: Dict[str, float] = defaultdict(float)
    oldest: Dict[str, int] = defaultdict(int)
    for bill in facts.invoices:
        if bill.is_sales or bill.status in {"cancelled", "draft", "refunded"} or bill.outstanding <= 0.01:
            continue
        if (bill.invoice_type or "").strip().lower() != "purchase":
            continue
        who = bill.vendor_name or bill.customer_name
        owed[who] += bill.outstanding
        if bill.due_date is not None:
            oldest[who] = max(oldest[who], (_now() - bill.due_date).days)
    if not owed:
        return Answer(_said(
            hinglish,
            "Aapko kisi supplier ko paise nahi dene hain. Maine saare bill dekh liye.",
            "You do not have to pay any supplier. I checked all your bills.",
        ))
    rows = sorted(owed.items(), key=lambda r: -r[1])
    total, (first, most) = sum(owed.values()), rows[0]
    head = _said(
        hinglish,
        f"Aapko **{money.money(total)}** dene hain. Sabse zyada **{first}** ko: **{money.money(most)}**.",
        f"You have to pay **{money.money(total)}**. The most is to **{first}**: **{money.money(most)}**.",
    )
    if len(rows) == 1:
        head = _said(
            hinglish,
            f"Aapko **{first}** ko **{money.money(most)}** dene hain.",
            f"You have to pay **{first}** **{money.money(most)}**.",
        )
    table = "\n".join(
        [_said(hinglish, "| Supplier | Dena hai | Late |", "| Supplier | To pay | Late |"), "| :--- | :--- | :--- |"]
        + [
            f"| **{who}** | {money.money(amount)} | {f'{oldest[who]} ' + _said(hinglish, 'din', 'days') if oldest[who] > 0 else '-'} |"
            for who, amount in rows[:10]
        ]
    )
    return Answer(f"{head}\n\n{table}" if len(rows) > 1 else head)


def what_if(facts: InventoryFacts, hinglish: bool, sentence: Any) -> Answer:
    """What one would earn at another price. Nothing is changed."""
    product = sentence.products[0]
    price, cost, now = float(sentence.numbers[0]), product.cost_price, product.selling_price
    name = f"**{product.name}**"
    make = (("Haan, yeh rate karo", f"change price of {product.name} to {sentence.numbers[0]}"),) if hinglish else (
        ("Yes, set this price", f"change price of {product.name} to {sentence.numbers[0]}"),
    )
    if cost <= 0:
        return Answer(_said(
            hinglish,
            f"{name} ka kharid daam nahi likha hai, isliye fayda nahi bata sakti. Abhi rate {money.money(now)} hai.",
            f"I do not know what you pay for {name}, so I cannot tell the profit. The price now is {money.money(now)}.",
        ), make)
    earn, earns = price - cost, now - cost
    if earn <= 0:
        return Answer(_said(
            hinglish,
            f"{money.money(price)} mein {name} bechenge to har piece pe **{money.money(-earn)}** ka nuksaan hoga. "
            f"Aap {money.money(cost)} mein kharidte hain.",
            f"At {money.money(price)} you lose **{money.money(-earn)}** on each {name}. You buy it for {money.money(cost)}.",
        ))
    than = _said(hinglish, "zyada", "more") if earn > earns else _said(hinglish, "kam", "less")
    change = abs(earn - earns)
    return Answer(_said(
        hinglish,
        f"{money.money(price)} mein {name} bechenge to har piece pe **{money.money(earn)}** bachega"
        + (f", abhi se {money.money(change)} {than}." if change >= 0.01 else ", abhi jitna hi."),
        f"At {money.money(price)} you make **{money.money(earn)}** on each {name}"
        + (f", {money.money(change)} {than} than now." if change >= 0.01 else ", the same as now."),
    ), make)


# What someone wants to do -> (say this, open that)
_WAYS: Tuple[Tuple[frozenset, Tuple[str, str], str], ...] = (
    (frozenset({"product", "naya", "new"}), ("add a new product", "naya product add karo"), "Add products by video"),
    (frozenset({"bill", "invoice", "sale", "billing"}), ("start a bill", "naya bill banao"), "Fast POS"),
    (frozenset({"customer", "grahak"}), ("add customer Ravi 9876500001", "customer Ravi 9876500001 add karo"), "Customers"),
    (frozenset({"supplier", "vendor"}), ("add supplier Metro 9876500002", "supplier Metro 9876500002 add karo"), "Suppliers"),
    (frozenset({"payment", "paisa", "paise", "udhaar"}), ("Sharma paid 500", "Sharma ne 500 diye"), "Late payments"),
    (frozenset({"price", "rate", "daam"}), ("change price of {p} to 20", "{p} ka rate 20 karo"), "Bulk Edit"),
    (frozenset({"expense", "kharcha"}), ("500 spent on petrol", "petrol mein 500 kharch hue"), "Expenses"),
    (frozenset({"order", "purchase"}), ("order 20 {p}", "20 {p} mangwa do"), "Purchase Orders"),
    (frozenset({"stock", "maal", "add"}), ("add 20 {p}", "20 {p} add karo"), "Stock In"),
    (frozenset({"scan", "barcode"}), ("", ""), "Barcode Scanner"),
    (frozenset({"setting", "settings", "change"}), ("", ""), "Settings"),
)


def how_to(facts: InventoryFacts, hinglish: bool, sentence: Any) -> Answer:
    words = set(concepts.hearing.latin(sentence.said).lower().replace("?", " ").split())
    words |= {w.rstrip("s") for w in words}
    example = facts.products[0].name if facts.products else "Maggi"
    for about, (english, hindi), screen in _WAYS:
        if not words & about:
            continue
        line = (hindi if hinglish else english).replace("{p}", example)
        if not line:
            return Answer(_said(hinglish, f"**{screen}** kholiye.", f"Open **{screen}**."), ((screen, f"open {screen}"),))
        return Answer(_said(
            hinglish,
            f"Bas mujhe boliye: *{line}*. Main card dikhaungi, aap haan boliye. Ya **{screen}** kholiye.",
            f"Just tell me: *{line}*. I will show you a card and you say yes. Or open **{screen}**.",
        ), ((screen, f"open {screen}"),))
    return Answer(_said(
        hinglish,
        f"Mujhse seedhe boliye. Jaise: *{example} kitna hai*, *20 {example} add karo*, ya *kya kam hai*.",
        f"Just talk to me. Like: *how many {example} do I have*, *add 20 {example}*, or *what is low*.",
    ), _starters(facts, hinglish))


def choose(options: List[Tuple[str, str]], hinglish: bool) -> Answer:
    """Asked when it could mean two things."""
    lines = "\n".join(f"{n}. {label}" for n, (label, _) in enumerate(options, start=1))
    return Answer(
        _said(hinglish, "Aap inme se kya pooch rahe hain?", "Did you mean one of these?") + f"\n\n{lines}",
        tuple(options),
    )


def aloud(labels: List[str], hinglish: bool) -> str:
    """The same question for someone who is listening and cannot see the list."""
    # Not the capital of a product's name: "Parle-G ka rate".
    ordinary = {shown.split()[0] for pair in understanding._SHOWN.values() for shown in pair}
    said = [label[:1].lower() + label[1:] if label.split()[0] in ordinary else label for label in labels[:3]]
    last = _said(hinglish, "ya", "or")
    listed = said[0] if len(said) == 1 else f"{', '.join(said[:-1])}, {last} {said[-1]}"
    return _said(hinglish, f"Aap kya pooch rahe hain: {listed}?", f"Did you mean: {listed}?")


def settle(
    name: str, sentence: Any, facts: InventoryFacts, hinglish: bool, can_view_invoices: bool
) -> Optional[Answer]:
    if name == "not_ours":
        return not_ours(facts, hinglish)
    if name == "by_day":
        return Answer(sales_days.answer(facts, hinglish, sentence, can_view_invoices))
    if name == "payable":
        return payable(facts, hinglish, can_view_invoices)
    if name == "how_to":
        return how_to(facts, hinglish, sentence)
    if name == "what_if" and sentence.products and sentence.numbers:
        return what_if(facts, hinglish, sentence)
    return None
