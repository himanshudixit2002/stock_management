""""Aaj kitni bikri hui?" - what was sold in a day, a week or a month.

The question a shopkeeper asks most, and one the ninety day totals cannot
answer. It is counted from the shop's own sales bills by the rule the app's
reports use: drafts and cancelled bills are not sales. What came back is taken off.
"""

from __future__ import annotations

import re
from collections import defaultdict
from dataclasses import dataclass
from datetime import date, timedelta
from typing import Any, Dict, List, Optional, Sequence, Tuple

import facts as fact_layer
import money
from facts import InventoryFacts, InvoiceFact, _local_date, _now

_SALES = (
    r"sales?|sell|selling|sold|bikri|bik(?:a|i|e|ta|ti|te)|bech\w*|kama\w*|earn\w*|income|revenue|profit|munaf\w*|fayda|faida|"
    r"turnover|collection|galla|business|dhand[ha]*|bills?"
)
_WHEN = (
    r"today|aaj|yesterday|kal|parso|(?:this|last|is|pichh?le|pichh?la|guzre) (?:week|month|year|haft\w*|mahin\w*|saal)|"
    r"(?:last|past|pichh?le) (?:\{n\}|\d+) (?:days?|din|weeks?|haft\w*|months?|mahin\w*)"
)
_WHICH = r"(?:which|what|kis|kaun\w*|kons[aei]) (?:day|month|din|mahin\w*)\b"
_ABOUT_PRODUCTS = re.compile(
    r"\b(?:best|top|most|least|slow\w*|which (?:product|item|thing)\w*|kya(?! (?:aaj|kal|hui|hua|rahi))|kaun\w* (?:sa |si |se )?(?:maal|saman|cheez|product|item)\w*|"
    r"order|buy|mangwa\w*|expir\w*|khatam|low|owe\w*|udha\w*|baki|pay|due|overdue|offer|grow\w*|badha\w*)\b|\{[gc]\}"
)
_ASKS = re.compile(rf"\b(?:{_SALES})\b.*\b(?:{_WHEN})\b|\b(?:{_WHEN})\b.*\b(?:{_SALES})\b")
_BEST_DAY = re.compile(rf"\b{_WHICH}.*\b(?:{_SALES}|busy|busiest|bheed)\b|\b(?:busiest|best) (?:day|month)\b")
_PROFIT = re.compile(r"\b(?:profit|earn\w*|kama\w*|munaf\w*|fayda|faida|margin|income)\b")

_DAYS_HI = ("Somvaar", "Mangalvaar", "Budhvaar", "Guruvaar", "Shukravaar", "Shanivaar", "Ravivaar")


def asks(bare: str) -> bool:
    """Whether [bare], a sentence with its names taken out, is about sales in some days."""
    if _BEST_DAY.search(bare):
        return True
    if "{n}" in re.sub(rf"\b(?:{_WHEN})\b", " ", bare):
        return False                             # "sold 5 maggi today" tells, it does not ask
    return bool(_ASKS.search(bare)) and not _ABOUT_PRODUCTS.search(bare)


@dataclass
class Period:
    start: date
    end: date                                    # the last day in it
    en: str
    hi: str
    before: Optional["Period"] = None            # what to hold it against


def period(said: str, today: date) -> Period:
    """The days [said] is about. Today, when it does not say."""
    text = said.lower()

    def one(day: date, en: str, hi: str) -> Period:
        return Period(day, day, en, hi)

    counted = re.search(r"\b(?:last|past|pichh?le) (\d+) (days?|din|weeks?|haft\w*|months?|mahin\w*)", text)
    if counted:
        n = max(1, min(366, int(counted[1])))
        days = n * (7 if counted[2][:2] in {"we", "ha"} else 30 if counted[2][:2] in {"mo", "ma"} else 1)
        start = today - timedelta(days=days - 1)
        return Period(
            start, today, f"in the last {days} days", f"pichle {days} din mein",
            Period(start - timedelta(days=days), start - timedelta(days=1), f"the {days} days before", f"usse pehle ke {days} din mein"),
        )
    if re.search(r"\b(?:yesterday|kal)\b", text):
        day = today - timedelta(days=1)
        found = one(day, "yesterday", "kal")
        found.before = one(day - timedelta(days=1), "the day before", "parso")
        return found
    if "parso" in text:
        return one(today - timedelta(days=2), "the day before yesterday", "parso")
    monday = today - timedelta(days=today.weekday())
    if re.search(r"\b(?:last|pichh?l\w|guzre) (?:week|haft\w*)", text):
        return Period(monday - timedelta(days=7), monday - timedelta(days=1), "last week", "pichle hafte")
    if re.search(r"\b(?:this week|is haft\w*)", text):
        return Period(monday, today, "this week", "is hafte", Period(monday - timedelta(days=7), monday - timedelta(days=1), "all of last week", "pichle poore hafte"))
    first = today.replace(day=1)
    end = first - timedelta(days=1)
    last_month = Period(end.replace(day=1), end, "last month", "pichle mahine")
    if re.search(r"\b(?:last|pichh?l\w|guzre) (?:month|mahin\w*)", text):
        return last_month
    if re.search(r"\b(?:this month|is mahin\w*)", text):
        return Period(first, today, "this month", "is mahine", Period(last_month.start, last_month.end, "all of last month", "pichle poore mahine"))
    if re.search(r"\b(?:this year|is saal)", text):
        return Period(today.replace(month=1, day=1), today, "this year", "is saal")
    if re.search(r"\b(?:last year|pichh?le saal)", text):
        return Period(date(today.year - 1, 1, 1), date(today.year - 1, 12, 31), "last year", "pichle saal")
    found = one(today, "today", "aaj")
    found.before = one(today - timedelta(days=1), "yesterday", "kal")
    return found


def _bills(facts: InventoryFacts) -> List[Tuple[date, InvoiceFact]]:
    return [
        (_local_date(b.invoice_date), b) for b in facts.invoices
        if b.is_sales and b.status not in {"draft", "cancelled", "refunded"} and b.invoice_date is not None
    ]


def _sold(bills: Sequence[InvoiceFact]) -> float:
    return sum(max(0.0, b.grand_total - b.credited_amount) for b in bills)


def answer(facts: InventoryFacts, hinglish: bool, sentence: Any, may_see_bills: bool) -> str:
    def say(hindi: str, english: str) -> str:
        return hindi if hinglish else english

    if not may_see_bills:
        return say(
            "Aap bills nahi dekh sakte. Admin se **View Invoices** chalu karvaiye.",
            "You are not allowed to see bills. Ask an admin to turn on **View Invoices** for you.",
        )
    bills = _bills(facts)
    if not bills:
        return say(
            "Abhi app mein koi bill nahi hai, isliye bikri nahi bata sakti. Bill banaiye, phir roz ka hisaab dungi.",
            "There are no sales bills in the app yet, so I can't tell. Make bills here and I will give you each day's sales.",
        )
    today = _local_date(_now())
    bare = getattr(sentence, "bare", "") or ""
    said = bare
    for number in getattr(sentence, "numbers", None) or []:
        said = said.replace("{n}", str(number), 1)
    if _BEST_DAY.search(bare):
        return _best_day(bills, today, say, hinglish, month=bool(re.search(r"\b(?:month|mahin\w*)\b", bare)))
    asked = period(said, today)
    products = list(getattr(sentence, "products", None) or [])
    if products:
        return _of_product(products[0], bills, asked, say)

    inside = [b for day, b in bills if asked.start <= day <= asked.end]
    amount = money.money(_sold(inside))
    count = len(inside)
    if not inside:
        head = say(f"{asked.hi.capitalize()} koi bill nahi bana.", f"No sales bills {asked.en}{' yet' if asked.end == today else ''}.")
    else:
        head = say(
            f"{asked.hi.capitalize()} **{amount}** ki bikri hui, **{count}** bill mein.",
            f"You sold **{amount}** {asked.en}, on **{count}** {'bill' if count == 1 else 'bills'}.",
        )
    if inside and _PROFIT.search(bare):
        known = [b for b in inside if b.profit is not None]
        if known:
            made = sum(b.profit for b in known)
            head += say(f" Usme munafa **{money.money(made)}**.", f" Your profit on it is **{money.money(made)}**.")
            if len(known) < len(inside) or any(b.cost_unknown for b in known):
                head += say(" Kuch cheezon ka kharid rate likha nahi tha, woh isme nahi hai.", " Some items had no buying price, so they are not in it.")
        else:
            head += say(" Munafa nahi bata sakti: kharid rate likha nahi tha.", " I can't tell the profit: no buying price was written down.")
    if asked.before is not None:
        was = [b for day, b in bills if asked.before.start <= day <= asked.before.end]
        if was:
            head += say(f" {asked.before.hi.capitalize()} **{money.money(_sold(was))}** thi.", f" {asked.before.en.capitalize()} it was **{money.money(_sold(was))}**.")
    if len(facts.invoices) >= fact_layer.MAX_INVOICES:
        head += say(" Bills bahut zyada hain, isliye yeh pura nahi bhi ho sakta.", " You have a great many bills, so this may not be all of them.")
    if asked.end > asked.start and len({day for day, b in bills if asked.start <= day <= asked.end}) > 1:
        by_day: Dict[date, List[InvoiceFact]] = defaultdict(list)
        for day, bill in bills:
            if asked.start <= day <= asked.end:
                by_day[day].append(bill)
        rows = [
            f"| **{day.day} {day:%b}** | {money.money(_sold(on))} | {len(on)} |"
            for day, on in sorted(by_day.items(), reverse=True)[:10]
        ]
        head += "\n\n" + "\n".join([say("| Din | Bikri | Bill |", "| Day | Sold | Bills |"), "| :--- | :--- | :--- |", *rows])
    return head


def _of_product(product: Any, bills: List[Tuple[date, InvoiceFact]], asked: Period, say: Any) -> str:
    sold = sum(
        line.quantity for day, bill in bills if asked.start <= day <= asked.end for line in bill.lines
        if line.product_id == product.id or not line.product_id and line.product_name.strip().lower() == product.name.strip().lower()
    )
    unit = product.unit or "pcs"
    if not sold:
        return say(f"{asked.hi.capitalize()} bill par **{product.name}** nahi bika.", f"No **{product.name}** was sold on a bill {asked.en}.")
    return say(
        f"{asked.hi.capitalize()} **{product.name}** ke **{sold} {unit}** bike, bill ke hisaab se.",
        f"You sold **{sold} {unit}** of **{product.name}** {asked.en}, going by your bills.",
    )


def _best_day(bills: List[Tuple[date, InvoiceFact]], today: date, say: Any, hinglish: bool, month: bool) -> str:
    if month:
        months: Dict[Tuple[int, int], List[InvoiceFact]] = defaultdict(list)
        for day, bill in bills:
            months[(day.year, day.month)].append(bill)
        if len(months) < 2:
            return say("Abhi ek hi mahine ke bill hain. Do teen mahine baad bata paungi.", "There are bills for only one month so far. Ask me again in a month or two.")
        (year, number), best = max(months.items(), key=lambda kv: _sold(kv[1]))
        name = f"{date(year, number, 1):%B %Y}"
        return say(f"Sabse zyada bikri **{name}** mein hui: **{money.money(_sold(best))}**.", f"Your best month was **{name}**: **{money.money(_sold(best))}**.")
    since = today - timedelta(days=89)
    by_day: Dict[date, List[InvoiceFact]] = defaultdict(list)
    for day, bill in bills:
        if since <= day <= today:
            by_day[day].append(bill)
    if not by_day:
        return say("Pichle 90 din mein koi bill nahi hai.", "There are no bills in the last 90 days.")
    top, on = max(by_day.items(), key=lambda kv: _sold(kv[1]))
    if len(by_day) < 14:
        return say(
            f"Sabse zyada bikri **{top.day} {top:%b}** ko hui: **{money.money(_sold(on))}**. Kaunsa din achha hai, yeh do hafte ke bill ke baad bataungi.",
            f"Your best day so far was **{top.day} {top:%b}**: **{money.money(_sold(on))}**. After two weeks of bills I can tell you which weekday is best.",
        )
    first = max(since, min(by_day))
    total: Dict[int, float] = defaultdict(float)
    for day, sold in by_day.items():
        total[day.weekday()] += _sold(sold)
    times = {w: max(1, sum((first + timedelta(days=n)).weekday() == w for n in range((today - first).days + 1))) for w in range(7)}
    best = max(range(7), key=lambda w: total[w] / times[w])
    name = _DAYS_HI[best] if hinglish else f"{date(2024, 1, 1 + best):%A}"
    each = money.money(total[best] / times[best])
    return say(
        f"**{name}** ko sabse zyada bikri hoti hai, kareeb **{each}**. Sabse achha din **{top.day} {top:%b}** tha: **{money.money(_sold(on))}**.",
        f"**{name}** is your best day, about **{each}** each time. Your best single day was **{top.day} {top:%b}**: **{money.money(_sold(on))}**.",
    )
