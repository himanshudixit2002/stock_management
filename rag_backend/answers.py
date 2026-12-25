"""Answers, worked out and worded by code.

One function for each thing somebody can ask about (``asks.ABOUT``). Each takes the
figures from ``facts.py`` and ``sums.py`` and says them the way a helper would: the
answer in the first sentence, short enough to be read out in a busy shop, then a
small table or a picture for whoever wants to look.

Two languages, easy English and Hinglish. No figure is ever missing its meaning:
unknown is said to be unknown, never shown as nothing.
"""

from __future__ import annotations

from collections import Counter
from dataclasses import dataclass, field, replace
from datetime import date, datetime, timedelta, timezone
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple

import facts as fact_layer
import expenses
import language
import persona
import sums
import who
from asks import OVER_TIME, Ask, Thing
from facts import InventoryFacts, ProductFact
from money import grouped, rupees
from names import names_for

ROWS = 20
BARS = 8


@dataclass
class Answer:
    text: str
    kind: str = "report"                 # report | prose | product_detail | clarification
    visual: Optional[Dict[str, Any]] = None
    items: Optional[List[Dict[str, Any]]] = None
    # Things to tap when Nova asks back: {name, barcode?, stock?, note?}.
    options: Optional[List[Dict[str, Any]]] = None
    chips: List[Dict[str, str]] = field(default_factory=list)
    actions: List[Dict[str, str]] = field(default_factory=list)
    steps: List[Tuple[str, str, str]] = field(default_factory=list)
    used: Counter = field(default_factory=Counter)
    # What a bare "haan" to this answer would mean.
    offer: Optional[Ask] = None
    # Which part of the question [options] fill in, as ``changes.answered`` reads it.
    slot: str = ""
    # The products it is about, for "and its price?".
    about: List[str] = field(default_factory=list)

    def evidence(self, facts: InventoryFacts) -> Optional[Dict[str, Any]]:
        if not self.used:
            return None
        return {
            "as_of": datetime.fromtimestamp(facts.generated_at, tz=timezone.utc).isoformat(),
            "records": [{"kind": k, "count": n} for k, n in self.used.items() if n],
        }


# ---------------------------------------------------------------------------
# Saying things
# ---------------------------------------------------------------------------


def say(hindi: str, english: str) -> str:
    return hindi if language.is_hinglish("") else english


def num(value: float) -> str:
    """1,20,000 and 2.5: whole numbers whole, commas the Indian way."""
    return grouped(round(value)) if abs(value - round(value)) < 0.005 else f"{value:,.1f}"


def joined(names: Sequence[str]) -> str:
    names = [f"**{n}**" for n in names]
    word = say(" aur ", " and ")
    return word.join([", ".join(names[:-1]), names[-1]]) if len(names) > 1 else "".join(names)


def some(names: Sequence[str], most: int = 3, people: bool = False) -> str:
    """"**Milk**, **Atta** and 4 more"."""
    if len(names) <= most:
        return joined(names)
    rest = len(names) - most + 1
    return ", ".join(f"**{n}**" for n in names[: most - 1]) + say(f" aur {rest} {'log' if people else 'cheezein'}", f" and {rest} more")


def cheez(n: int) -> str:
    return "cheez" if n == 1 else "cheezein"


def table(heads: Sequence[str], rows: Sequence[Sequence[str]]) -> str:
    lines = ["| " + " | ".join(heads) + " |", "| " + " | ".join([":---"] * len(heads)) + " |"]
    lines += ["| " + " | ".join(str(c).replace("|", "/") for c in row) + " |" for row in rows[:ROWS]]
    more = len(rows) - ROWS
    if more > 0:
        lines.append("\n" + say(f"_Aur {more} hain._", f"_{more} more._"))
    return "\n\n" + "\n".join(lines)


def days_text(n: float) -> str:
    n = int(n)
    if n <= 0:
        return say("aaj", "today")
    return say(f"{n} din", "1 day" if n == 1 else f"{n} days")


def lasts(p: ProductFact) -> str:
    if p.quantity <= 0:
        return say("khatam", "finished")
    if not p.sells:
        return say("nahi bikta", "not selling")
    return say("1 saal se zyada", "over a year") if p.days_of_supply > 365 else days_text(p.days_of_supply)


def unit_of(p: ProductFact, n: float) -> str:
    unit = p.unit or "pcs"
    return {"pcs": "piece" if n == 1 or language.is_hinglish("") else "pieces"}.get(unit, unit)


def item_rows(products: Sequence[ProductFact]) -> List[Dict[str, Any]]:
    """The rows behind a list, for the app's cards."""
    return [
        {
            "id": p.id, "barcode": p.barcode, "name": p.name, "stock": p.quantity, "available": p.available_qty,
            "threshold": p.min_threshold, "category": p.category, "unit": p.unit,
            "suggested_reorder_qty": p.suggested_reorder_qty,
            "days_of_cover": None if p.days_of_supply >= 999 else round(p.days_of_supply, 1), "health": p.health,
        }
        for p in products[:ROWS]
    ]


# ---------------------------------------------------------------------------
# Pictures
# ---------------------------------------------------------------------------


def bars(title: str, rows: Sequence[Tuple[str, float, str, str]], form: str = "number", unit: str = "",
         target: Optional[Sequence[float]] = None, instead: bool = False) -> Optional[Dict[str, Any]]:
    """(name, value, note, tone) as a bar chart, when there is something to compare."""
    rows = list(rows)[:BARS]
    if len(rows) < 2 or not any(r[1] for r in rows):
        return None
    items = [{"label": n, "value": round(float(v), 2), "secondary": note or None, "tone": tone} for n, v, note, tone in rows]
    for item, at in zip(items, target or []):
        item["target"] = at
    chart: Dict[str, Any] = {"type": "bar_chart", "title": title, "unit": unit, "format": form, "items": items}
    if instead:
        chart["replaces_table"] = True
    return chart


def against(title: str, columns: Sequence[str], rows: Sequence[Tuple[str, Sequence[Optional[float]], str, bool]]) -> Tuple[str, Dict[str, Any]]:
    """Things next to each other: (label, a value for each, format, whether more is better).
    As a table for whoever reads it as text, and as the app's card."""
    def show(value: Optional[float], form: str) -> str:
        return "-" if value is None else rupees(value) if form == "currency" else num(value)

    def best(values: Sequence[Optional[float]], matters: bool) -> Optional[int]:
        known = [v for v in values if v is not None]
        return values.index(max(known)) if matters and len(known) > 1 and known.count(max(known)) == 1 else None

    rows = [row for row in rows if any(v is not None for v in row[1])]
    body = table(["", *columns], [[f"**{label}**", *(show(v, form) for v in values)] for label, values, form, _ in rows])
    return body, {
        "type": "comparison", "title": title, "columns": list(columns), "replaces_table": True,
        "rows": [{"label": label, "values": [None if v is None else round(float(v), 2) for v in values], "format": form, "best": best(list(values), matters)}
                 for label, values, form, matters in rows],
    }


def product_card(p: ProductFact) -> Dict[str, Any]:
    state = "out_of_stock" if p.is_out_of_stock else "low_stock" if p.is_low_stock else p.health
    label = {
        "out_of_stock": "Out of stock", "low_stock": "Low stock", "at_risk": "Will finish soon", "dead_stock": "Not selling",
        "no_history": "Sales not written down", "overstocked": "More than needed",
    }.get(state, "Good")
    known = p.margin_pct is not None
    return {
        "type": "product_card", "name": p.name, "barcode": p.barcode, "category": p.category, "stock": p.quantity,
        "available": p.available_qty, "held": p.held_quantity, "threshold": p.min_threshold, "unit": p.unit or "pcs",
        "cost_price": round(p.cost_price, 2), "selling_price": round(p.selling_price, 2),
        "margin": round(p.unit_margin, 2) if known else None, "margin_pct": p.margin_pct,
        "health": state, "status_label": label, "days_of_cover": None if p.days_of_supply >= 999 else round(p.days_of_supply, 1),
        "burn_rate": round(p.daily_burn_rate, 2), "location": p.location,
        "suggested_reorder_qty": p.suggested_reorder_qty, "stock_value": round(p.stock_value, 2),
    }


# ---------------------------------------------------------------------------
# Which products
# ---------------------------------------------------------------------------


@dataclass
class Scope:
    """The part of the shop a question is about."""

    products: List[ProductFact]
    places: List[str] = field(default_factory=list)
    # " in Dairy", " from Mehta Pharma"; empty for the whole shop.
    where: str = ""
    # Products were named, one by one or by a word that fits several.
    named: bool = False
    # What was left out, said before the rest.
    lead: str = ""
    # Something that was named is not in this shop, and this says so.
    stop: Optional[Answer] = None

    @property
    def whole(self) -> bool:
        return not self.where and not self.named and not self.lead

    def left(self, p: ProductFact) -> int:
        return sums.stock_at(p, self.places)


def not_here(said: str, facts: InventoryFacts, kind: str = "product") -> Answer:
    said = " ".join(w[:1].upper() + w[1:] for w in said.split())
    names = names_for(facts)
    if kind == "product":
        near = [n for n in names.near(said)[:4]] if facts.products else []
        text = say(f"**{said}** aapki list mein nahi hai.", f"**{said}** is not in your list.")
        return Answer(text, "prose", options=None, chips=[{"label": n, "prompt": n} for n in near[:3]] if len(facts.products) > 40 else [])
    known = {"customer": facts.customer_names, "supplier": facts.supplier_names, "category": facts.category_names,
             "place": facts.known_locations}[kind]
    what = {"customer": ("customer", "customer"), "supplier": ("supplier", "supplier"), "category": ("category", "category"),
            "place": ("jagah", "place")}[kind]
    text = say(f"**{said}** naam ki koi {what[0]} nahi mili." if kind in {"category", "place"} else f"**{said}** naam ka koi {what[0]} nahi mila.",
               f"I can't find a {what[1]} called **{said}**.")
    if known:
        text += say(f" Aapke paas hain: {some(known, 6)}.", f" You have {some(known, 6)}.")
    return Answer(text, "prose")


def which_of(kind: str, said: str, choices: Sequence[str]) -> Answer:
    return Answer(
        say(f"Kaunsa **{said}**?", f"Which **{said}**?"), "clarification", options=[{"name": c} for c in list(choices)[:6]],
        slot={"customer": "party"}.get(kind, kind),
    )


def scope_of(ask: Ask, facts: InventoryFacts) -> Scope:
    names = names_for(facts)
    rows = list(facts.products)
    where: List[str] = []
    places: List[str] = []

    for kind, said in (("category", ask.category), ("supplier", ask.supplier), ("place", ask.place)):
        if not said:
            continue
        chosen, choices = names.groups(kind, said)
        if not chosen:
            # "Dairy" the model took for a category may be a brand or a part of names.
            found = names.find(said)
            if found.status in {"none", "maybe"}:
                return Scope([], stop=which_of(kind, said, choices) if choices else not_here(said, facts, kind))
            ids = {p.id for p in found.products}
            rows = [p for p in rows if p.id in ids]
            where.append(say(f" {said} mein", f" for {said}"))
            continue
        name = say(" aur ", " and ").join(chosen)
        if kind == "place":
            places += chosen
            rows = [p for p in rows if any(c in p.location_quantities for c in chosen)]
            where.append(say(f" {name} mein", f" in {name}"))
        else:
            rows = [p for p in rows if (p.is_in(chosen) if kind == "category" else p.vendor_name in chosen)]
            where.append(say(f" {name} {'mein' if kind == 'category' else 'ke maal mein'}", f" {'in' if kind == 'category' else 'from'} {name}"))
    named = False
    if ask.things:
        chosen: List[ProductFact] = []
        for thing in ask.things:
            found = names.find(thing.name)
            if found.status == "none":
                return Scope([], stop=not_here(thing.name, facts))
            if found.status == "maybe":
                return Scope([], stop=Answer(persona.not_quite(thing.name, found.products[0].name, language.is_hinglish("")), "clarification", options=[{"name": p.name, "barcode": p.barcode, "stock": p.quantity} for p in found.products], slot=f"thing:{ask.things.index(thing)}"))
            chosen += [p for p in found.products if p not in chosen]
        ids = {p.id for p in rows}
        rows, named = [p for p in chosen if p.id in ids] or chosen, True
    left_out: List[str] = []
    for said in ask.leave_out:
        gone: set = set()
        for kind in ("category", "supplier"):
            name, _ = names.one(kind, said)
            if name:
                gone = {p.id for p in facts.products if p.is_in({name}) or p.vendor_name == name}
                left_out.append(name)
                break
        else:
            found = names.find(said)
            if found.status != "maybe":          # "butter" is no reason to leave out the batteries
                gone = {p.id for p in found.products}
                left_out += [p.name for p in found.products[:1]]
        rows = [p for p in rows if p.id not in gone]
    lead = say(f"{joined(left_out)} chhodkar: ", f"Leaving out {joined(left_out)}: ") if left_out else ""
    return Scope(rows, places, "".join(where), named, lead)


def _between(ask: Ask, value: Optional[float]) -> bool:
    if value is None:
        return False
    return not (ask.above and value <= ask.above or ask.below and value >= ask.below)


# ---------------------------------------------------------------------------
# What is left, what to buy
# ---------------------------------------------------------------------------


def ordering(products: Sequence[ProductFact], scope: Optional[Ask] = None) -> Tuple[str, Optional[Ask], List[Dict[str, str]]]:
    """An offer to order, the form a yes stands for, and its button.

    With [scope], the question the products came from, all of them are offered together.
    """
    needed = [p for p in products if p.suggested_reorder_qty > 0 and who.may(*who.ORDER)]
    if not needed:
        return "", None, []
    first = needed[0]
    if scope is not None and len(needed) > 1:
        return (
            say(" Jo mangwana hai, sabka order bana doon?", " Shall I order what is needed?"),
            Ask(do="order", every="to_buy", category=scope.category, supplier=scope.supplier, leave_out=list(scope.leave_out)),
            [{"label": say("Sab mangwao", "Order them"), "prompt": f"order everything that needs buying{' in ' + scope.category if scope.category else ' from ' + scope.supplier if scope.supplier else ''}", "icon": "order"}],
        )
    n = first.suggested_reorder_qty
    return (
        say(f" **{n} {first.name}** mangwa loon?", f" Shall I order **{n} {first.name}**?"),
        Ask(do="order", things=[Thing(first.name, n)]),
        [{"label": f"Order {n}", "prompt": f"order {n} {first.name}", "icon": "order"}],
    )


def _low(ask: Ask, facts: InventoryFacts, scope: Scope, only_out: bool = False) -> Answer:
    gone = [p for p in scope.products if scope.left(p) <= 0]
    little = [] if only_out else [p for p in scope.products if 0 < scope.left(p) <= p.min_threshold]
    if ask.above or ask.below:
        gone, little = [], [p for p in scope.products if _between(ask, scope.left(p))]
    # The one that sells most is missed most.
    gone.sort(key=lambda p: (-p.daily_burn_rate, p.name))
    little.sort(key=lambda p: (p.days_of_supply, scope.left(p)))
    rows = gone + little
    used = Counter(products=len(scope.products))
    if not scope.products:
        return Answer(say(f"Yahan{scope.where} koi product nahi hai.", f"There are no products{scope.where}."), "prose")
    if not rows:
        text = say(
            f"Kuch bhi {'khatam' if only_out else 'kam'} nahi hai{scope.where}. Maine **{len(scope.products)}** cheezein dekhi.",
            f"Nothing is {'finished' if only_out else 'running low'}{scope.where}. I checked **{len(scope.products)}** products.",
        )
        if only_out and (low := [p for p in scope.products if p.is_low_stock]):
            text += say(f" Par {some([p.name for p in low])} kam {'hai' if len(low) == 1 else 'hain'}.", f" But {some([p.name for p in low])} {'is' if len(low) == 1 else 'are'} low.")
        return Answer(text, "prose", used=used)
    said = []
    if gone:
        names = some([p.name for p in gone])
        said.append(say(f"{names} khatam {'hai' if len(gone) == 1 else 'hain'}{scope.where}.", f"{names} {'is' if len(gone) == 1 else 'are'} finished{scope.where}."))
    if little:
        names = some([p.name for p in little])
        said.append(say(f"{names} {'bhi ' if gone else ''}kam {'hai' if len(little) == 1 else 'hain'}{'' if gone else scope.where}.", f"{names} {'is' if len(little) == 1 else 'are'} {'also ' if gone else ''}low{'' if gone else scope.where}."))
    if len(rows) == 1 and scope.left(rows[0]) > 0:
        p = rows[0]
        said = [say(f"**{p.name}** kam hai{scope.where}: **{scope.left(p)}** bache hain.", f"**{p.name}** is low{scope.where}: **{scope.left(p)}** left.")]
    ask_order, offer, buttons = ordering([p for p in rows if p.needs_reorder], ask)
    chart = bars(
        say("Kitna bacha hai", "How much is left"),
        [(p.name, scope.left(p), say(f"limit {p.min_threshold}, {lasts(p)}", f"limit {p.min_threshold}, {lasts(p)}"), "danger" if scope.left(p) <= 0 else "warning") for p in rows],
        target=[p.min_threshold for p in rows], instead=len(rows) <= BARS,
    )
    return Answer(
        " ".join(said) + ask_order
        + table([say("Cheez", "Product"), say("Bacha", "Left"), say("Limit", "Limit"), say("Chalega", "Lasts")],
                [[f"**{p.name}**", num(scope.left(p)), num(p.min_threshold), lasts(p)] for p in rows]),
        visual=chart, items=item_rows(rows), used=used, offer=offer, actions=buttons + [{"label": "To buy", "open": "reorder", "icon": "open"}],
        steps=[("Kept what is at its limit or below" if not only_out else "Kept what is at zero", f"{len(rows)} of {len(scope.products)}", "filter")],
        about=[p.id for p in rows],
    )


def _to_buy(ask: Ask, facts: InventoryFacts, scope: Scope) -> Answer:
    ids = {p.id for p in scope.products}
    rows = [p for p in facts.needs_reorder if p.id in ids]
    used = Counter(products=len(scope.products))
    # Written down already. Asking for them again would order them twice.
    ready = [p for p in rows if p.drafted >= p.suggested_reorder_qty]
    rows = [p for p in rows if p not in ready]
    unsent = say(f" {some([p.name for p in ready])} ka order bana hua hai, bas supplier ko bhejna baaki hai.", f" An order for {some([p.name for p in ready])} is written, but not sent to the supplier yet.") if ready else ""
    to_orders = [{"label": say("Order dekhiye", "See the orders"), "open": "purchaseOrders", "icon": "open"}] if ready else []
    if not rows and ready:
        return Answer(unsent.strip(), "prose", used=used, actions=to_orders)
    if not rows:
        coming = [p for p in scope.products if p.on_the_way > 0]
        text = say(f"Abhi kuch mangwane ki zaroorat nahi{scope.where}.", f"Nothing to buy right now{scope.where}.")
        if coming:
            text += say(f" {some([p.name for p in coming])} pehle se order mein hai.", f" {some([p.name for p in coming])} {'is' if len(coming) == 1 else 'are'} already on order.")
        return Answer(text, "prose", used=used)
    first = rows[0]
    amount = sum(p.suggested_reorder_qty * p.cost_price for p in rows)
    if len(rows) == 1:
        text = say(f"**{first.suggested_reorder_qty} {first.name}** mangwana hai{scope.where}.", f"Buy **{first.suggested_reorder_qty} {first.name}**{scope.where}.")
    else:
        text = say(f"**{len(rows)}** cheezein mangwani hain{scope.where}. Pehle **{first.suggested_reorder_qty} {first.name}**.",
                   f"**{len(rows)}** things to buy{scope.where}. First **{first.suggested_reorder_qty} {first.name}**.")
    if amount > 0 and len(rows) > 1:
        text += say(f" Sab milake kareeb **{rupees(amount)}**.", f" About **{rupees(amount)}** for all of it.")
    # The shop's own limit says low and the sales say it can wait. Both are worth knowing.
    waits = [p for p in scope.products if p.is_low_stock and not p.needs_reorder]
    if waits:
        text += say(f" {some([p.name for p in waits])} limit se kam {'hai' if len(waits) == 1 else 'hain'}, par abhi chalega.", f" {some([p.name for p in waits])} {'is' if len(waits) == 1 else 'are'} below your limit too, but will last.")
    text += unsent
    offer: Optional[Ask] = None
    if who.may(*who.ORDER):
        text += say(" Sabka order bana doon?", " Shall I order all of it?") if len(rows) > 1 else say(" Order bana doon?", " Shall I order it?")
        offer = Ask(do="order", every="to_buy", category=ask.category, supplier=ask.supplier) if len(rows) > 1 else Ask(do="order", things=[Thing(first.name, first.suggested_reorder_qty)])
    return Answer(
        text + table([say("Cheez", "Product"), say("Bacha", "Left"), say("Chalega", "Lasts"), say("Mangwaiye", "Buy"), "Supplier"],
                     [[f"**{p.name}**", num(p.available_qty), lasts(p), f"**{num(p.suggested_reorder_qty)}**", p.vendor_name or "-"] for p in rows]),
        items=item_rows(rows), used=used, offer=offer, about=[p.id for p in rows],
        steps=[("Compared stock with how fast it sells", f"{len(rows)} to buy of {len(scope.products)}", "compute")],
        actions=[{"label": "Order all" if len(rows) > 1 else "Order it", "prompt": "order everything that needs buying" if len(rows) > 1 else f"order {first.suggested_reorder_qty} {first.name}", "icon": "order"},
                 {"label": "To buy", "open": "reorder", "icon": "open"}] + to_orders,
        visual=bars(say("Kitna mangwana hai", "How much to buy"), [(p.name, p.suggested_reorder_qty, lasts(p), "danger" if p.quantity <= 0 else "warning") for p in rows]),
    )


def _finish_first(ask: Ask, facts: InventoryFacts, scope: Scope) -> Answer:
    rows = sorted((p for p in scope.products if p.sells and p.quantity > 0), key=lambda p: (p.days_of_supply, p.name))
    used = Counter(products=len(scope.products))
    if not rows:
        return Answer(say("Abhi nahi bata sakti: bikri likhi nahi hai. Bill banaiye ya stock out likhiye, phir bataungi.",
                          "I can't tell yet: no sales are written down. Make bills or write stock out, and I will know."), "prose", used=used)
    first = rows[0]
    text = say(f"Sabse pehle **{first.name}** khatam hoga, kareeb **{days_text(first.days_of_supply)}** mein.",
               f"**{first.name}** will finish first, in about **{days_text(first.days_of_supply)}**.")
    gone = [p for p in scope.products if p.quantity <= 0 and p.sells]
    if gone:
        text += say(f" {some([p.name for p in gone])} toh khatam ho chuka hai.", f" {some([p.name for p in gone])} {'is' if len(gone) == 1 else 'are'} already finished.")
    ask_order, offer, buttons = ordering([first] if first.needs_reorder else gone)
    top = rows[: ask.top or 10]
    return Answer(
        text + ask_order + table([say("Cheez", "Product"), say("Bacha", "Left"), say("Roz bikta hai", "Sells a day"), say("Chalega", "Lasts")],
                                 [[f"**{p.name}**", num(p.quantity), _speed(p), lasts(p)] for p in top]),
        items=item_rows(top), used=used, offer=offer, actions=buttons, about=[first.id],
        visual=bars(say("Kitne din chalega", "Days it will last"), [(p.name, p.days_of_supply, say(f"{p.quantity} bache", f"{p.quantity} left"), "warning" if p.needs_reorder else "primary") for p in top], "days", "d"),
    )


def _speed(p: ProductFact) -> str:
    """"about 2 a day", never a tenth of a biscuit."""
    d = p.daily_burn_rate
    if d >= 1:
        return num(round(d))
    if d * 7 >= 1:
        return say(f"{round(d * 7)} hafte mein", f"{round(d * 7)} a week")
    return say(f"{max(1, round(d * 30))} mahine mein", f"{max(1, round(d * 30))} a month")


def _not_selling(ask: Ask, facts: InventoryFacts, scope: Scope) -> Answer:
    used = Counter(products=len(scope.products))
    if not facts.history_is_reliable:
        return Answer(say("Abhi nahi bata sakti: bahut kam cheezon ki bikri likhi hai. Bill banaiye ya stock out likhiye.",
                          "I can't tell yet: hardly any sales are written down. Make bills, or write stock out as you sell."), "prose", used=used)
    days = ask.days or fact_layer.NOT_SELLING_DAYS
    ids = {p.id for p in scope.products}
    rows = [p for p in facts.not_selling(days) if p.id in ids]
    if not rows:
        return Answer(say(f"Sab kuch bik raha hai{scope.where}: **{days}** din mein har cheez biki.", f"Everything sells{scope.where}: each product was sold in the last **{days}** days."), "prose", used=used)
    stuck = sum(p.cost_value for p in rows)
    text = say(f"{some([p.name for p in rows])} **{days}** din se nahi {'bika' if len(rows) == 1 else 'bike'}{scope.where}.",
               f"{some([p.name for p in rows])} {'has' if len(rows) == 1 else 'have'} not sold in **{days}** days{scope.where}.")
    if stuck > 0:
        text += say(f" **{rupees(stuck)}** phansa hai.", f" **{rupees(stuck)}** is stuck in {'it' if len(rows) == 1 else 'them'}.")
    return Answer(
        text + table([say("Cheez", "Product"), say("Bacha", "Left"), *([say("Paisa phansa", "Money stuck")] if stuck > 0 else []), say("Aakhri bikri", "Last sold")],
                     [[f"**{p.name}**", num(p.quantity), *([rupees(p.cost_value) if p.cost_price else "-"] if stuck > 0 else []),
                       say(f"{p.days_since_last_sale} din pehle", f"{p.days_since_last_sale} days ago") if p.days_since_last_sale is not None else say("4 mahine mein nahi", "not in 4 months")] for p in rows]),
        items=item_rows(rows), used=used, about=[p.id for p in rows], actions=[{"label": "Stock not selling", "open": "deadStock", "icon": "open"}],
        visual=bars(say("Paisa phansa", "Money stuck"), [(p.name, p.cost_value, say(f"{p.quantity} bache", f"{p.quantity} left"), "warning") for p in rows], "currency") if stuck > 0 else None,
    )


def _too_much(ask: Ask, facts: InventoryFacts, scope: Scope) -> Answer:
    ids = {p.id for p in scope.products}
    rows = [p for p in facts.overstocked if p.id in ids]
    idle = [p for p in facts.not_selling() if p.id in ids] if facts.history_is_reliable else []
    also = say(f" {some([p.name for p in idle])} toh bik hi nahi {'raha' if len(idle) == 1 else 'rahe'}.", f" And nobody buys {some([p.name for p in idle])}.") if idle else ""
    if not rows and idle:
        return _not_selling(ask, facts, scope)
    if not rows:
        return Answer(say(f"Kuch bhi zaroorat se zyada nahi hai{scope.where}.", f"You don't have too much of anything{scope.where}."), "prose", used=Counter(products=len(scope.products)))
    return Answer(
        say(f"{some([p.name for p in rows])} zaroorat se zyada {'hai' if len(rows) == 1 else 'hain'}: 3 mahine se zyada chalega. Agli baar kam mangwaiye.",
            f"You have too much {some([p.name for p in rows])}: enough for over 3 months. Buy less next time.") + also
        + table([say("Cheez", "Product"), say("Bacha", "Left"), say("Chalega", "Lasts"), *([say("Paisa laga", "Money in it")] if who.may(*who.COSTS) else [])],
                [[f"**{p.name}**", num(p.quantity), lasts(p), *([rupees(p.cost_value) if p.cost_price else "-"] if who.may(*who.COSTS) else [])] for p in rows]),
        items=item_rows(rows), used=Counter(products=len(scope.products)), about=[p.id for p in rows],
    )


def _expiring(ask: Ask, facts: InventoryFacts, scope: Scope, already: bool = False) -> Answer:
    if not facts.batches:
        return Answer(say("Kisi maal ki expiry date likhi nahi hai. **Batches** page par likhiye, phir main yaad dilaungi.",
                          "No expiry dates are written down. Add them on the **Batches** page and I will remind you."), "prose",
                      actions=[{"label": "Batches", "open": "batchTracking", "icon": "open"}])
    ids = {p.id for p in scope.products}
    mine = lambda b: b.product_id in ids or scope.whole  # noqa: E731
    days = ask.days or fact_layer.EXPIRY_SOON_DAYS
    gone = [b for b in facts.expired() if mine(b)]
    soon = [] if already else [b for b in facts.expiring(days) if mine(b)]
    used = Counter(batches=sum(1 for b in facts.batches if mine(b)))
    if scope.named and not gone and not soon:
        dated = sorted((b for b in facts.batches if mine(b) and b.quantity > 0 and b.expiry_date), key=lambda b: b.expiry_date or datetime.max)
        if dated:
            b, left = dated[0], dated[0].days_until_expiry() or 0
            when = f"{fact_layer.local_day(b.expiry_date):%d %b %Y}" if b.expiry_date else ""
            return Answer(say(f"**{b.product_name}** abhi theek hai: **{when}** ko expire hoga, **{left}** din baad.", f"**{b.product_name}** is fine: it expires on **{when}**, in **{left}** days."), "prose", used=used)
        return Answer(say(f"{joined([p.name for p in scope.products[:3]])} ki expiry likhi nahi hai.", f"No expiry date is written down for {joined([p.name for p in scope.products[:3]])}."), "prose", used=used)
    if not gone and not soon:
        return Answer(say("Kuch bhi expire nahi hua hai." if already else f"Agle **{days}** din mein kuch expire nahi hoga{scope.where}.",
                          "Nothing has expired." if already else f"Nothing expires in the next **{days}** days{scope.where}."), "prose", used=used)
    said = []
    if gone:
        names = list(dict.fromkeys(b.product_name for b in gone))
        said.append(say(f"{some(names)} expire ho {'chuka hai' if len(names) == 1 else 'chuke hain'}, shelf se hata dijiye.", f"{some(names)} {'has' if len(names) == 1 else 'have'} expired. Take {'it' if len(names) == 1 else 'them'} off the shelf."))
    if soon:
        b, left = soon[0], soon[0].days_until_expiry() or 0
        said.append(say(f"**{b.product_name}** {days_text(left)}{' mein' if left > 0 else ''} expire hoga.", f"**{b.product_name}** expires {'today' if left <= 0 else 'in ' + days_text(left)}."))
        others = list(dict.fromkeys(x.product_name for x in soon[1:] if x.product_name != b.product_name))
        if others:
            said.append(say(f"Phir {some(others)}.", f"Then {some(others)}."))
    rows = [[f"**{b.product_name}**", b.batch_number or "-", num(b.quantity), f"{fact_layer.local_day(b.expiry_date):%d %b %Y}" if b.expiry_date else "-",
             say("expire", "expired") if b in gone else days_text(b.days_until_expiry() or 0)] for b in [*gone, *soon]]
    return Answer(" ".join(said) + table([say("Cheez", "Product"), "Batch", say("Kitne", "How many"), "Expiry", say("Kab", "When")], rows),
                  used=used, actions=[{"label": "Expiry alerts", "open": "expiryAlerts", "icon": "open"}], about=[b.product_id for b in [*gone, *soon]][:5])


# ---------------------------------------------------------------------------
# Prices and profit
# ---------------------------------------------------------------------------


def _by_margin(ask: Ask, facts: InventoryFacts, scope: Scope, which: str) -> Answer:
    known = [p for p in scope.products if p.margin_pct is not None]
    missing = [p for p in scope.products if p.cost_price <= 0 and p.quantity > 0]
    used = Counter(products=len(known))
    note = say(f"\n\n_{len(missing)} cheezon ka kharid rate likha nahi hai, woh isme nahi hain._", f"\n\n_{len(missing)} products have no buying price, so they are left out._") if missing else ""
    if not known:
        return Answer(say("Kisi cheez ka kharid rate likha nahi hai, isliye munafa nahi bata sakti.", "No buying prices are written down, so I can't tell the profit."), "prose", used=used)
    worst = sorted(known, key=lambda p: (p.margin_pct, p.name))
    if which == "loss":
        rows = [p for p in worst if (p.margin_pct or 0) <= 0]
        if not rows:
            return Answer(say("Kuch bhi nuksaan mein nahi bik raha.", "Nothing sells at a loss.") + note, "prose", used=used)
        p = rows[0]
        one = len(rows) == 1
        text = say(f"{some([x.name for x in rows])} nuksaan mein bik {'raha hai' if one else 'rahe hain'}: {'' if one else f'**{p.name}** '}**{rupees(p.cost_price)}** mein aata hai, **{rupees(p.selling_price)}** mein bikta hai.",
                   f"{some([x.name for x in rows])} {'sells' if one else 'sell'} at a loss: {'it' if one else f'**{p.name}**'} costs **{rupees(p.cost_price)}** and sells for **{rupees(p.selling_price)}**.")
    elif which == "low_profit":
        rows = worst[: ask.top or 10]
        p = rows[0]
        text = say(f"Sabse kam kamai **{p.name}** mein hai: ek par **{rupees(p.unit_margin)}** (**{p.margin_pct:.1f}%**).", f"You earn least on **{p.name}**: **{rupees(p.unit_margin)}** on one (**{p.margin_pct:.1f}%**).")
        if len(rows) > 1:
            text += say(f" Phir {joined([x.name for x in rows[1:3]])}.", f" Then {joined([x.name for x in rows[1:3]])}.")
    else:
        rows = sorted(known, key=lambda p: (-(p.margin_pct or 0), p.name))[: ask.top or 10]
        p, most = rows[0], max(known, key=lambda x: x.unit_margin)
        text = say(f"Sabse zyada kamai **{p.name}** mein hai: **{p.margin_pct:.1f}%**, ek par **{rupees(p.unit_margin)}**.", f"You earn most on **{p.name}**: **{p.margin_pct:.1f}%**, that is **{rupees(p.unit_margin)}** on one.")
        if most is not p and most.unit_margin > p.unit_margin:
            text += say(f" Rupaye mein **{most.name}**: **{rupees(most.unit_margin)}**.", f" In rupees it is **{most.name}**: **{rupees(most.unit_margin)}** on one.")
    return Answer(
        text + table([say("Cheez", "Product"), say("Kharid", "Buying"), say("Bechna", "Selling"), say("Ek par", "On one"), "%"],
                     [[f"**{p.name}**", rupees(p.cost_price), rupees(p.selling_price), rupees(p.unit_margin), f"{p.margin_pct:.1f}%"] for p in rows]) + note,
        items=item_rows(rows), used=used, about=[p.id for p in rows[:1]],
        visual=bars(say("Kamai %", "Profit %"), [(p.name, p.margin_pct or 0, rupees(p.unit_margin), "danger" if (p.margin_pct or 0) <= 0 else "primary") for p in rows], unit="%"),
        actions=[{"label": f"Change price of {rows[0].name}"[:40], "prompt": f"change price of {rows[0].name}", "icon": "price"}] if which != "high_profit" else [],
    )


def _by_price(ask: Ask, facts: InventoryFacts, scope: Scope, dear: bool) -> Answer:
    rows = sorted((p for p in scope.products if p.selling_price > 0), key=lambda p: (-p.selling_price if dear else p.selling_price, p.name))
    if not rows:
        return Answer(say("Kisi cheez ka rate likha nahi hai.", "No prices are written down."), "prose")
    p, shown = rows[0], rows[: ask.top or 5]
    text = say(f"Sabse {'mehenga' if dear else 'sasta'} **{p.name}** hai{scope.where}: **{rupees(p.selling_price)}**.", f"The {'costliest' if dear else 'cheapest'}{scope.where} is **{p.name}**: **{rupees(p.selling_price)}**.")
    return Answer(text + table([say("Cheez", "Product"), "Rate", say("Bacha", "Left")], [[f"**{x.name}**", rupees(x.selling_price), num(x.quantity)] for x in shown]),
                  items=item_rows(shown), used=Counter(products=len(rows)), about=[p.id],
                  visual=bars("Rate", [(x.name, x.selling_price, "", "primary") for x in shown], "currency"))


# ---------------------------------------------------------------------------
# One figure of some products
# ---------------------------------------------------------------------------

Figure = Tuple[str, str, Callable[[ProductFact, Scope], str]]
_FIGURES: Dict[str, Figure] = {
    "stock": ("Bacha", "Left", lambda p, s: num(s.left(p))),
    "price": ("Rate", "Price", lambda p, s: rupees(p.selling_price) if p.selling_price else "-"),
    "cost": ("Kharid rate", "Buying price", lambda p, s: rupees(p.cost_price) if p.cost_price else "-"),
    "profit_each": ("Ek par kamai", "Profit on one", lambda p, s: f"{rupees(p.unit_margin)} ({p.margin_pct:.1f}%)" if p.margin_pct is not None else "-"),
    "days_left": ("Chalega", "Lasts", lambda p, s: lasts(p)),
    "place": ("Kahan", "Where", lambda p, s: ", ".join(f"{k} ({v})" for k, v in p.location_quantities.items() if v > 0) or "-"),
    "supplier": ("Supplier", "Supplier", lambda p, s: p.vendor_name or "-"),
    "worth": ("Kitne ka maal", "Worth", lambda p, s: rupees(s.left(p) * p.selling_price)),
}


def _one(ask: Ask, facts: InventoryFacts, p: ProductFact, scope: Scope) -> Answer:
    """One figure of one product, in one sentence, with its card."""
    about, left = ask.about or "stock", scope.left(p)
    unit = unit_of(p, left)
    offer: Optional[Ask] = None
    tail, buttons = "", []
    at = f" {scope.places[0]} mein" if scope.places else ""
    if about == "price":
        text = say(f"**{p.name}** ka rate **{rupees(p.selling_price)}** hai.", f"**{p.name}** sells for **{rupees(p.selling_price)}**.") if p.selling_price else say(f"**{p.name}** ka rate likha nahi hai.", f"No price is written down for **{p.name}**.")
    elif about == "cost":
        text = say(f"**{p.name}** aapko **{rupees(p.cost_price)}** mein padta hai.", f"**{p.name}** costs you **{rupees(p.cost_price)}**.") if p.cost_price else say(f"**{p.name}** ka kharid rate likha nahi hai.", f"No buying price is written down for **{p.name}**.")
    elif about == "profit_each":
        if p.margin_pct is None:
            text = say(f"Nahi bata sakti: **{p.name}** ka {'kharid ' if p.cost_price <= 0 else ''}rate likha nahi hai.", f"I can't tell: **{p.name}** has no {'buying ' if p.cost_price <= 0 else ''}price written down.")
        elif p.unit_margin <= 0:
            text = say(f"**{p.name}** par kamai nahi, nuksaan hai: **{rupees(p.cost_price)}** mein aata hai, **{rupees(p.selling_price)}** mein bikta hai.", f"**{p.name}** makes no profit: it costs **{rupees(p.cost_price)}** and sells for **{rupees(p.selling_price)}**.")
        else:
            text = say(f"Har **{p.name}** par **{rupees(p.unit_margin)}** bachte hain, yaani **{p.margin_pct:.1f}%**.", f"You earn **{rupees(p.unit_margin)}** on each **{p.name}**, that is **{p.margin_pct:.1f}%**.")
    elif about == "days_left":
        if p.quantity <= 0:
            text = say(f"**{p.name}** khatam ho chuka hai.", f"**{p.name}** is already finished.")
        elif not p.sells:
            text = say(f"**{p.name}** abhi bik nahi raha, **{p.quantity}** pade hain.", f"**{p.name}** is not selling now, and **{p.quantity}** are left.")
        else:
            text = say(f"**{p.name}** kareeb **{days_text(p.days_of_supply)}** chalega: **{p.quantity}** bache hain.", f"**{p.name}** will last about **{days_text(p.days_of_supply)}**: **{p.quantity}** left.")
    elif about == "place":
        spots = [(k, v) for k, v in p.location_quantities.items() if v > 0]
        if len(spots) > 1:
            text = say(f"**{p.name}** " + " aur ".join(f"**{k}** mein {v}" for k, v in spots) + " hain.", f"**{p.name}** is in " + " and ".join(f"**{k}** ({v})" for k, v in spots) + ".")
        elif spots:
            text = say(f"**{p.name}** **{spots[0][0]}** mein hai, {spots[0][1]} {unit}.", f"**{p.name}** is in **{spots[0][0]}**, {spots[0][1]} {unit}.")
        else:
            text = say(f"**{p.name}** khatam hai, isliye kahin nahi rakha.", f"**{p.name}** is finished, so it is not kept anywhere.") if p.quantity <= 0 else say(f"**{p.name}** kahan rakha hai, yeh likha nahi hai.", f"Where **{p.name}** is kept is not written down.")
    elif about == "supplier":
        text = say(f"**{p.name}** **{p.vendor_name}** se aata hai.", f"**{p.name}** comes from **{p.vendor_name}**.") if p.vendor_name else say(f"**{p.name}** ka supplier likha nahi hai.", f"No supplier is written down for **{p.name}**.")
    elif about == "worth":
        cost = left * p.cost_price
        text = say(f"**{p.name}** mein aapke **{rupees(cost)}** lage hain: **{num(left)}** pieces.", f"**{rupees(cost)}** of your money is in **{p.name}**: **{num(left)}** pieces.") if ask.buying and cost else say(f"**{p.name}** ka maal **{rupees(left * p.selling_price)}** ka hai" + (f", kharid **{rupees(cost)}**" if cost else "") + ".", f"Your **{p.name}** is worth **{rupees(left * p.selling_price)}**" + (f", and cost you **{rupees(cost)}**" if cost else "") + ".")
    else:
        if left <= 0:
            text = say(f"**{p.name}** khatam hai{at}.", f"**{p.name}** is finished" + (f" in {scope.places[0]}" if scope.places else "") + ".")
        else:
            packs = f" ({p.in_packs(left)})" if p.has_pack else ""
            text = say(f"**{p.name}** ke **{num(left)}** {unit}{packs} hain{at}", f"You have **{num(left)}** {unit}{packs} of **{p.name}**" + (f" in {scope.places[0]}" if scope.places else "")) + (say(", kam hai.", ", which is low.") if p.is_low_stock and not scope.places else ".")
            if p.held_quantity and not scope.places:
                text += say(f" Inme se **{p.held_quantity}** alag rakhe hain.", f" **{p.held_quantity}** of them are kept aside.")
        if about == "details":
            more = []
            if p.selling_price:
                more.append(say(f"Rate **{rupees(p.selling_price)}**", f"It sells for **{rupees(p.selling_price)}**"))
            if p.sells:
                more.append(say(f"kareeb **{days_text(p.days_of_supply)}** chalega", f"it lasts about **{days_text(p.days_of_supply)}**"))
            if more:
                text += " " + ", ".join(more) + "."
    if about in {"stock", "days_left", "details"} and p.needs_reorder:
        tail, offer, buttons = ordering([p])
    if p.on_the_way and about in {"stock", "days_left", "details"}:
        text += say(f" **{p.on_the_way}** order mein hain.", f" **{p.on_the_way}** more are on order.")
    buttons = buttons + [{"label": "Change price", "prompt": f"change price of {p.name}", "icon": "price"}] if about in {"price", "profit_each", "cost"} else buttons
    return Answer(text + tail, "product_detail", visual=product_card(p), items=item_rows([p]), used=Counter(products=1), offer=offer,
                  about=[p.id], actions=buttons, steps=[(f"Found {p.name}", p.category, "link")])


SIDE_BY_SIDE = 4


def side_by_side(rows: Sequence[ProductFact]) -> Answer:
    """Two to four products next to each other: which one sells, and which one earns."""
    month = {p.id: p.daily_burn_rate * 30 if p.sells else 0.0 for p in rows}
    earns = {p.id: month[p.id] * p.unit_margin for p in rows if p.margin_pct is not None}
    by_speed = sorted(rows, key=lambda p: -month[p.id])
    if not any(month.values()):
        text = say(f"{joined([p.name for p in rows])} abhi nahi bik rahe.", f"{joined([p.name for p in rows])} are not selling now.")
        priced = sorted((p for p in rows if p.id in earns), key=lambda p: -p.unit_margin)
        if len(priced) == len(rows) and priced[0].unit_margin > priced[1].unit_margin:
            text += say(f" Ek par sabse zyada **{priced[0].name}** mein bachta hai: **{rupees(priced[0].unit_margin)}**.", f" On one piece **{priced[0].name}** earns most: **{rupees(priced[0].unit_margin)}**.")
    elif len(earns) == len(rows) and max(earns.values()) > 0:
        first, *rest = sorted(rows, key=lambda p: -earns[p.id])
        text = say(f"**{first.name}** se zyada kamai hai: mahine mein kareeb **{rupees(round(earns[first.id]))}**. " + ", ".join(f"**{p.name}** se **{rupees(round(earns[p.id]))}**" for p in rest) + ".",
                   f"**{first.name}** earns you {'more' if len(rows) == 2 else 'most'}: about **{rupees(round(earns[first.id]))}** a month, against " + " and ".join(f"**{rupees(round(earns[p.id]))}** for **{p.name}**" for p in rest) + ".")
        if by_speed[0] is not first:
            text += say(f" Bikta zyada **{by_speed[0].name}** hai, par ek par kam bachta hai.", f" **{by_speed[0].name}** sells more, but leaves less on each.")
    else:
        others = ", ".join(f"**{p.name}** **{num(round(month[p.id]))}**" for p in by_speed[1:])
        text = say(f"**{by_speed[0].name}** zyada bikta hai: mahine mein kareeb **{num(round(month[by_speed[0].id]))}**. {others}.", f"**{by_speed[0].name}** sells more: about **{num(round(month[by_speed[0].id]))}** a month. {others}.")
        if any(p.id not in earns for p in rows) and who.may(*who.COSTS):
            text += say(" Kamai nahi bata sakti: sabka kharid rate likha nahi hai.", " I can't compare the profit: not all have a buying price.")
    body, card = against(" / ".join(p.name for p in rows), [p.name for p in rows], [
        (say("Bacha", "Left"), [p.quantity for p in rows], "number", False),
        ("Rate" if language.is_hinglish("") else "Price", [p.selling_price or None for p in rows], "currency", False),
        (say("Mahine mein bikta hai", "Sold in a month, about"), [round(month[p.id]) for p in rows], "number", True),
        (say("Ek par kamai", "Earned on one"), [p.unit_margin if p.margin_pct is not None else None for p in rows], "currency", True),
        (say("Mahine ki kamai", "Earned in a month, about"), [round(earns[p.id]) if p.id in earns else None for p in rows], "currency", True),
    ])
    low = min((p for p in rows if p.needs_reorder), key=lambda p: p.days_of_supply, default=None)
    tail, offer, buttons = ordering([low]) if low else ("", None, [])
    if low and tail:
        tail = say(f" **{low.name}** kam ho raha hai,", f" **{low.name}** is getting low.") + tail
    return Answer(text + tail + body, items=item_rows(rows), used=Counter(products=len(rows)), about=[p.id for p in rows], offer=offer, actions=buttons, visual=card,
                  steps=[(say("Saath rakh kar dekha", "Held them side by side"), ", ".join(p.name for p in rows), "compute")])


def _figure(ask: Ask, facts: InventoryFacts, scope: Scope) -> Answer:
    about = ask.about or "stock"
    rows = scope.products
    if scope.named and len(rows) == 1:
        return _one(ask, facts, rows[0], scope)
    if about == "details" and scope.named and 1 < len(rows) == len(ask.things) <= SIDE_BY_SIDE:
        return side_by_side(rows)
    if about == "details":
        about = "stock"
    if about == "supplier" and ask.supplier or about == "place" and ask.place:
        return _products(ask, facts, scope)      # "what do I get from Mehta"
    if ask.above or ask.below:
        value = {"price": lambda p: p.selling_price, "cost": lambda p: p.cost_price, "profit_each": lambda p: p.margin_pct,
                 "days_left": lambda p: p.days_of_supply, "worth": lambda p: scope.left(p) * p.selling_price}.get(about, scope.left)
        rows = [p for p in rows if _between(ask, value(p))]
        limit = say(" aur ".join(x for x in (f"{num(ask.above)} se zyada" if ask.above else "", f"{num(ask.below)} se kam" if ask.below else "") if x),
                    " and ".join(x for x in (f"more than {num(ask.above)}" if ask.above else "", f"less than {num(ask.below)}" if ask.below else "") if x))
        head = say(f"**{len(rows)}** cheezein {limit}{scope.where}.", f"**{len(rows)}** {'product' if len(rows) == 1 else 'products'} with {limit}{scope.where}.")
        return _rows_with(about, rows, scope, head)
    if ask.per in {"category", "supplier", "place", "brand"}:
        return _by_group(ask, facts, scope, about)
    if scope.named:
        # "Amul kitna hai" fits several: each one's figure says more than "which one?".
        if about == "stock":
            head = say(f"**{len(rows)}** cheezein milin, kul **{num(sum(scope.left(p) for p in rows))}**.", f"I found **{len(rows)}** of them, **{num(sum(scope.left(p) for p in rows))}** pieces in all.")
        else:
            head = ", ".join(f"**{p.name}** {_FIGURES[about][2](p, scope)}" for p in rows[:3]) + ("." if len(rows) <= 3 else say(f" aur {len(rows) - 3}.", f" and {len(rows) - 3} more."))
        return _rows_with(about, rows, scope, head)
    if about == "stock" and ask.rank:
        rows = sorted(rows, key=lambda p: (scope.left(p) if ask.rank == "least" else -scope.left(p), p.name))[: ask.top or 5]
        if not rows:
            return _products(ask, facts, scope)
        side = say("kam", "least") if ask.rank == "least" else say("zyada", "most")
        head = say(f"Sabse {side} **{rows[0].name}** hai{scope.where}: **{num(scope.left(rows[0]))}**.", f"You have the {side} of **{rows[0].name}**{scope.where}: **{num(scope.left(rows[0]))}**.")
        return _rows_with(about, rows, scope, head)
    if about in {"stock", "worth", "cost"}:
        return _worth(ask, facts, scope, units_first=about == "stock")
    if about in {"price", "profit_each"}:
        if ask.rank and about == "price":
            return _by_price(ask, facts, scope, ask.rank == "most")
        if about == "profit_each":
            return _by_margin(ask, facts, scope, "low_profit" if ask.rank == "least" else "high_profit")
    if about == "days_left":
        return _finish_first(ask, facts, scope)
    hindi, english = {"price": ("ke rate", "the prices"), "cost": ("ke kharid rate", "the buying prices"), "place": ("kahan rakhi hain", "where to find"),
                      "supplier": ("kahan se aati hain", "the suppliers")}.get(about, ("", ""))
    head = say(f"**{len(rows)}** {cheez(len(rows))}{scope.where} {hindi}".rstrip() + ".", f"Here {'is' if about == 'place' else 'are'} {english or 'the'} {'' if about == 'place' else 'of '}**{len(rows)}** {'product' if len(rows) == 1 else 'products'}{scope.where}.")
    return _rows_with(about, rows, scope, head)


def _rows_with(about: str, rows: Sequence[ProductFact], scope: Scope, head: str) -> Answer:
    hindi, english, show = _FIGURES.get(about, _FIGURES["stock"])
    heads, columns = [say("Cheez", "Product"), say(hindi, english)], [show]
    if about != "stock":
        heads.append(say("Bacha", "Left"))
        columns.append(_FIGURES["stock"][2])
    if not rows:
        return Answer(head, "prose")
    return Answer(head + table(heads, [[f"**{p.name}**", *(c(p, scope) for c in columns)] for p in rows]), items=item_rows(rows),
                  used=Counter(products=len(rows)), about=[p.id for p in rows[:5]])


def _worth(ask: Ask, facts: InventoryFacts, scope: Scope, units_first: bool = False) -> Answer:
    w = sums.worth(scope.products, scope.places)
    rows = sorted(scope.products, key=lambda p: -scope.left(p) * p.selling_price)
    if units_first:
        text = say(f"**{num(w['units'])}** pieces hain{scope.where}, **{len(rows)}** cheezon mein, bechne par **{rupees(w['selling'])}** ke.", f"You have **{num(w['units'])}** pieces{scope.where}, of **{len(rows)}** products, worth **{rupees(w['selling'])}** at selling price.")
    elif ask.buying or ask.about == "cost":
        text = say(f"Aapka maal{scope.where} kharid rate par **{rupees(w['buying'])}** ka hai. Bechne par **{rupees(w['selling'])}**.", f"Your stock{scope.where} cost you **{rupees(w['buying'])}**. It sells for **{rupees(w['selling'])}**.")
    else:
        text = say(f"Aapki **{len(rows)}** cheezein{scope.where} bechne par **{rupees(w['selling'])}** ki hain.", f"Your **{len(rows)}** products{scope.where} are worth **{rupees(w['selling'])}** at selling price.")
        if w["buying"] and not w["no_cost"]:
            text += say(f" Sab bik jaye to **{rupees(w['selling'] - w['buying'])}** ki kamai.", f" Sell it all and you earn **{rupees(w['selling'] - w['buying'])}**.")
    if w["no_cost"] and who.may(*who.COSTS):
        text += say(f" **{w['no_cost']}** cheezon ka kharid rate likha nahi hai.", f" **{w['no_cost']}** products have no buying price.")
    shown = [p for p in rows if scope.left(p) > 0][:10]
    return Answer(
        text + table([say("Cheez", "Product"), say("Bacha", "Left"), say("Bechne par", "At selling price")], [[f"**{p.name}**", num(scope.left(p)), rupees(scope.left(p) * p.selling_price)] for p in shown]),
        used=Counter(products=len(rows)), items=item_rows(shown) if not scope.whole else None,
        visual=bars(say("Kitne ka maal", "Worth"), [(p.name, scope.left(p) * p.selling_price, p.category, "primary") for p in shown], "currency") if not scope.whole or not who.may(*who.COSTS) else {
            "type": "metrics", "title": say("Aapka maal", "Your stock"), "metrics": [
                {"label": say("Bechne par", "At selling price"), "value": round(w["selling"], 2), "format": "currency", "tone": "primary"},
                {"label": say("Kharid", "What it cost"), "value": round(w["buying"], 2), "format": "currency", "tone": "neutral"},
                {"label": say("Sab bika to kamai", "Profit if all is sold"), "value": round(w["selling"] - w["buying"], 2), "format": "currency", "tone": "success"},
            ]},
        chips=[{"label": say("Category ke hisaab se", "By category"), "prompt": "stock worth by category"}] if scope.whole else [],
    )


_KIND_WORD = {"category": ("category", "category"), "supplier": ("supplier", "supplier"), "place": ("jagah", "place"), "brand": ("brand", "brand")}


_KINDS_WORD = {"category": "categories", "supplier": "suppliers", "place": "places", "brand": "brands"}


def _by_group(ask: Ask, facts: InventoryFacts, scope: Scope, about: str) -> Answer:
    """One line for each category, supplier, brand or place."""
    ids = {p.id for p in scope.products}
    if about in {"price", "days_left", "finish_first"}:
        return _first_of_each(ask, facts, ids, about)
    if about == "profit_each":
        # What a group leaves is what was earned with it, not what one piece of it leaves.
        ask = replace(ask, about="earned", rank=ask.rank or "most")
        return answer(ask, facts) if who.missing("earned") else _sales(ask, facts, scope)
    conditions: Dict[str, Callable[[ProductFact], bool]] = {
        "low": lambda p: p.quantity <= p.min_threshold, "out": lambda p: p.quantity <= 0, "to_buy": lambda p: p.needs_reorder,
        "not_selling": lambda p: p.health == "dead_stock", "too_much": lambda p: p.health == "overstocked",
    }
    found: List[Tuple[str, float, int]] = []
    for name, members in sums.by_group(facts, ask.per).items():
        inside = [p for p in members if p.id in ids]
        at = [name] if ask.per == "place" else scope.places
        if about in conditions or about in {"products", "count_products"}:
            value: float = sum(1 for p in inside if about not in conditions or conditions[about](p))
        elif about in {"worth", "cost"}:
            value = sums.worth(inside, at)["buying" if about == "cost" or ask.buying else "selling"]
        else:
            value = sums.worth(inside, at)["units"]
        found.append((name, value, len(inside)))
    found = [f for f in found if f[2]]
    if not found:
        return Answer(say(f"Koi {_KIND_WORD[ask.per][0]} likhi nahi hai.", f"No {_KIND_WORD[ask.per][1]} is written down."), "prose")
    if about in conditions and not any(f[1] for f in found):
        return _answer(about, replace(ask, per=""), facts, scope)       # "nothing is low" says it
    found.sort(key=lambda f: (f[1] if ask.rank == "least" else -f[1], f[0]))
    is_money = about in {"worth", "cost"}
    counts = about in conditions or about in {"products", "count_products"}
    show = rupees if is_money else num
    name, value, _ = found[0]
    what = {"low": say("kam cheezein", "low products"), "out": say("khatam cheezein", "finished products"), "to_buy": say("mangwane wali cheezein", "things to buy"),
            "worth": "", "cost": ""}.get(about, say("cheezein", "products") if counts else say("pieces", "pieces"))
    how_many = say(f"**{len(found)}** {_KIND_WORD[ask.per][0]} hain. ", f"You have **{len(found)}** {_KINDS_WORD[ask.per]}. ") if about == "count_products" and not ask.rank else ""
    text = how_many + say(f"Sabse {'kam' if ask.rank == 'least' else 'zyada'} **{name}** mein: **{show(value)}** {what}".rstrip() + ".", f"**{name}** has the {'least' if ask.rank == 'least' else 'most'}: **{show(value)}** {what}".rstrip() + ".")
    rows = found[: ask.top or ROWS]
    return Answer(
        text + table([_KIND_WORD[ask.per][1].title(), say("Kitna", "How much") if not is_money else say("Kitne ka", "Worth"), say("Cheezein", "Products")], [[f"**{n}**", show(v), str(c)] for n, v, c in rows]),
        used=Counter(products=len(ids)), visual=bars(_KIND_WORD[ask.per][1].title(), [(n, v, say(f"{c} cheezein", f"{c} products"), "primary") for n, v, c in rows], "currency" if is_money else "number"),
    )


def _first_of_each(ask: Ask, facts: InventoryFacts, ids: set, about: str) -> Answer:
    """What stands out in each category or place: the costliest, or what finishes first."""
    soon, cheap = about != "price", ask.rank == "least"
    found = []
    for name, members in sums.by_group(facts, ask.per).items():
        rows = [p for p in members if p.id in ids and (p.sells and p.quantity > 0 if soon else p.selling_price > 0)]
        if rows:
            found.append((name, min(rows, key=lambda p: p.days_of_supply if soon else p.selling_price if cheap else -p.selling_price)))
    if not found:
        return Answer(say("Iske liye kuch likha nahi hai.", "Nothing is written down for that."), "prose")
    found.sort(key=lambda f: f[1].days_of_supply if soon else f[1].selling_price if cheap else -f[1].selling_price)
    what = say("jaldi khatam hoga", "finishes first") if soon else say("sasta", "the cheapest") if cheap else say("mehenga", "the costliest")
    show = lasts if soon else lambda p: rupees(p.selling_price)
    name, p = found[0]
    text = say(f"**{name}** mein sabse {what}: **{p.name}**, {show(p)}.", f"In **{name}**, **{p.name}** {'' if soon else 'is '}{what}: {show(p)}.")
    return Answer(text + table([_KIND_WORD[ask.per][1].title(), say("Cheez", "Product"), say("Chalega", "Lasts") if soon else "Rate"], [[f"**{n}**", x.name, show(x)] for n, x in found]), used=Counter(products=len(ids)))


def _products(ask: Ask, facts: InventoryFacts, scope: Scope) -> Answer:
    rows = sorted(scope.products, key=lambda p: p.name.lower())
    if not facts.products:
        return Answer(say("Abhi list khaali hai. Kahiye *naya product add karo*, ya shelf ka video banaiye.", "Your list is empty. Say *add a product*, or film your shelves."), "prose",
                      actions=[{"label": "Add products", "open": "shopScan", "icon": "open"}])
    kinds = len({p.counts_in for p in rows})
    text = say(f"**{len(rows)}** cheezein hain{scope.where}" + (f", **{kinds}** category mein." if scope.whole else "."), f"You have **{len(rows)}** products{scope.where}" + (f" in **{kinds}** categories." if scope.whole and kinds > 1 else "."))
    if not scope.whole and rows:
        text = say(f"**{len(rows)}** cheezein hain{scope.where}: {some([p.name for p in rows], 4)}.", f"**{len(rows)}** {'product' if len(rows) == 1 else 'products'}{scope.where}: {some([p.name for p in rows], 4)}.")
    if ask.about == "count_products" and scope.whole:
        return Answer(text, "prose", used=Counter(products=len(rows)), chips=[{"label": say("Sab dikhao", "Show them"), "prompt": "show all products"}])
    return Answer(text + table([say("Cheez", "Product"), say("Bacha", "Left"), "Rate", "Category"], [[f"**{p.name}**", num(scope.left(p)), rupees(p.selling_price) if p.selling_price else "-", p.category] for p in rows]),
                  items=item_rows(rows), used=Counter(products=len(rows)))


# ---------------------------------------------------------------------------
# Sales
# ---------------------------------------------------------------------------

_WHEN = {
    "today": ("aaj", "today"), "yesterday": ("kal", "yesterday"), "day_before": ("parso", "the day before yesterday"),
    "this_week": ("is hafte", "this week"), "last_week": ("pichle hafte", "last week"), "this_month": ("is mahine", "this month"),
    "last_month": ("pichle mahine", "last month"), "this_year": ("is saal", "this year"), "last_year": ("pichle saal", "last year"),
    "all": ("pichle 13 mahine mein", "in the last 13 months"),
}
_WEEKDAYS = (("Somvaar", "Monday"), ("Mangalvaar", "Tuesday"), ("Budhvaar", "Wednesday"), ("Guruvaar", "Thursday"),
             ("Shukravaar", "Friday"), ("Shanivaar", "Saturday"), ("Ravivaar", "Sunday"))


def when_text(days: sums.Days) -> str:
    if days.name == "last_days":
        return say(f"pichle {days.count} din mein", f"in the last {days.count} days")
    if days.name == "last_month":
        # Late in a month, "last month" can mean two things. Its name leaves one.
        return say(f"pichle mahine ({days.start:%B})", f"last month ({days.start:%B})")
    if days.name in {"this_year", "last_year"}:
        # April to March, as on the Reports page. Not everybody's year begins there.
        return say(*_WHEN[days.name]) + (say(" (April se)", " (since April)") if days.name == "this_year" else f" ({days.start:%b %Y} - {days.end:%b %Y})")
    hindi, english = _WHEN.get(days.name, _WHEN["today"])
    return say(hindi, english)


def _when_asked(days: sums.Days) -> str:
    """These days as a button asks for them, in words that ``phrases.json`` knows."""
    return f"last {days.count or days.length} days" if days.name in {"last_days", "all"} else _WHEN[days.name][1]


def _cap(text: str) -> str:
    return text[:1].upper() + text[1:]


def _row_name(row: sums.Row, per: str) -> str:
    if per == "day":
        return f"{date.fromisoformat(row.key):%d %b}".lstrip("0")
    if per == "weekday":
        return say(*_WEEKDAYS[int(row.key)])
    if per == "month":
        return f"{date.fromisoformat(row.key + '-01'):%B %Y}"
    return {"": say("Bina naam ke customer", "Walk-in customers")}.get(row.key, row.name) if per == "customer" else row.name


# By the permission that is missing.
NOT_FOR_YOU = {
    "canViewInvoices": ("Aap bills nahi dekh sakte. Admin se **View Invoices** chalu karvaiye.", "You are not allowed to see bills. Ask an admin to turn on **View Invoices** for you."),
    "canViewCosts": ("Kharid rate aur kamai sirf owner dekhte hain, ya jinhe unhone **See buying prices and profit** diya hai. Unse poochhiye.", "Buying prices and profit are for the owner, and for whoever they gave **See buying prices and profit**. Ask them."),
    "canViewReports": ("Aap dukaan ki kamai nahi dekh sakte. Admin se **View Reports** chalu karvaiye.", "You are not allowed to see what the shop earns. Ask an admin to turn on **View Reports** for you."),
    "canViewExpenses": ("Aap kharche nahi dekh sakte. Admin se **View Expenses** chalu karvaiye.", "You are not allowed to see expenses. Ask an admin to turn on **View Expenses** for you."),
}


def _sales(ask: Ask, facts: InventoryFacts, scope: Scope) -> Answer:
    names = names_for(facts)
    customer = ""
    if ask.party:
        customer, choices = names.one("customer", ask.party)
        if not customer:
            return which_of("customer", ask.party, choices) if choices else not_here(ask.party, facts, "customer")
    # "How many did I sell" of one product looks further back than "how was the sale".
    ranked = ask.about in {"best_sellers", "slow_sellers", "buyers"} or ask.per in {"weekday", "month", "customer", "category", "supplier", "brand", "product", "place"}
    when = ask.when or ("last_days" if ask.days else "all" if customer else "last_days" if ranked or scope.named or not scope.whole else "today")
    days = sums.days_for(when, ask.days or (30 if when == "last_days" and not scope.named or ask.when else 90))
    only = sums.Only(frozenset() if scope.whole else frozenset(p.id for p in scope.products), customer)
    if not facts.bills_loaded:
        return Answer(say("Bills abhi khul nahi rahe. Thodi der mein phir poochiye.", "I can't open your bills right now. Please ask again in a moment."), "prose")
    any_sale = any(i.is_sale and i.counts for i in facts.invoices) or bool(facts.loose_sales)
    if not any_sale:
        return Answer(say("Abhi app mein koi bikri likhi nahi hai. Bill banaiye, phir roz ka hisaab dungi.", "No sales are written down yet. Make bills here and I will tell you each day's sales."), "prose")
    if sums.too_old(days) and days.name != "all":
        return _too_old(ask.about, days)
    if not any(i.is_sale and i.counts for i in facts.invoices) and days.length > fact_layer.MOVES_DAYS:
        # Nothing but what left the shelf to go by, and that is not read any further back.
        days = sums.days_for("last_days", fact_layer.MOVES_DAYS)
    if ask.about == "buyers":
        return _buyers(ask, facts, scope, days, only)
    if ask.about in {"best_sellers", "slow_sellers"} or ask.per == "product" or (customer and not scope.named):
        return _sellers(ask, facts, scope, days, only, customer)
    if ask.per:
        return _sales_per(ask, facts, scope, days, only)
    return _sales_total(ask, facts, scope, days, only, customer)


def _too_old(about: str, days: sums.Days) -> Answer:
    return Answer(say(f"{_cap(when_text(days))} ka poora hisaab mere paas nahi hai: main 13 mahine tak ke bill dekhti hoon. App ki report mein sab hai.",
                      f"I don't have all of {when_text(days)}: I look at the bills of the last 13 months. The report in the app has all of it."), "prose", actions=[_report(about)])


def _at_most(row: sums.Row) -> str:
    """What to add when the profit is not the whole truth."""
    if row.at_most:
        return say(" Kuch cheezon ka kharid rate likha nahi hai, isliye asli kamai isse kam hai.", " Some goods have no buying price written down, so the real profit is lower.")
    return say(" Kuch cheezon ka kharid rate likha nahi tha, woh isme nahi hain.", " Some goods had no buying price, so they are not in it.") if row.cost_missing else ""


def _profit(row: sums.Row) -> str:
    """For a column: nothing where a buying price is missing, as on the Reports page."""
    return rupees(row.profit) if row.sure else "-"


def _report(about: str) -> Dict[str, str]:
    """The page of the app with the same figures."""
    return {"label": "Profit & Loss", "open": "profitLoss", "icon": "open"} if about == "earned" else {"label": say("Poori report", "Full report"), "open": "billingReports", "icon": "open"}


def _sales_total(ask: Ask, facts: InventoryFacts, scope: Scope, days: sums.Days, only: sums.Only, customer: str) -> Answer:
    s = sums.sales(facts, days, only, per="" if days.one else "month" if days.length > 92 else "day")
    t, when = s.total, when_text(days)
    used = Counter(bills=t.bills) if t.bills else Counter()
    steps = [("Added up the sales bills" if not s.from_stock else "Added up what left the shelf", f"{t.bills} bills, {when_text(days)}" if t.bills else when_text(days), "compute")]
    if scope.named or not scope.whole:
        what = joined([p.name for p in scope.products[:3]]) if scope.named else scope.where.strip()
        if t.units <= 0:
            each = _earned(t, scope.products) if ask.about == "earned" and scope.named and len(scope.products) == 1 and scope.products[0].margin_pct is not None else ""
            if each:
                each = say(f" Ek par **{rupees(scope.products[0].unit_margin)}** bachte hain.", f" You earn **{rupees(scope.products[0].unit_margin)}** on one.")
            return Answer(say(f"{_cap(when)} {what} nahi bika.", f"No {what} was sold {when}." if scope.named else f"Nothing was sold {when} {what}.") + each, "prose", used=used, about=[p.id for p in scope.products[:1]], steps=steps)
        text = say(f"{_cap(when)} {what} ke **{num(t.units)}** bike, **{rupees(t.paid)}** ke.", f"You sold **{num(t.units)}** {'of ' + what if scope.named else what} {when}, for **{rupees(t.paid)}**.")
        if ask.about == "earned":
            text += _earned(t, scope.products if scope.named else ())
        if days.name == "last_month":
            late = sums.sales(facts, sums.days_for("last_days", 30), only).total
            text += say(f" Pichle 30 din mein **{num(late.units)}**.", f" In the last 30 days: **{num(late.units)}**.")
        return Answer(text, "report", used=used or Counter(products=len(scope.products)), about=[p.id for p in scope.products[:1]], steps=steps,
                      visual=product_card(scope.products[0]) if scope.named and len(scope.products) == 1 else None)
    if not t.bills and not s.from_stock:
        text = say(f"{_cap(when)} abhi tak koi bill nahi bana." if days.name == "today" else f"{_cap(when)} koi bill nahi bana.", f"No bills {when}{' yet' if days.name == 'today' else ''}.")
        if s.without_bill:
            text += say(f" Bina bill ke **{rupees(s.without_bill)}** ka maal gaya.", f" Goods worth **{rupees(s.without_bill)}** went out without a bill.")
        return Answer(text, "prose", steps=steps)
    if ask.about == "earned":
        up_to = (" tak", " up to") if t.at_most else ("", "")
        text = say(f"{_cap(when)} **{rupees(t.profit)}**{up_to[0]} ki kamai hui, **{rupees(t.paid)}** ki bikri par.", f"You earned{up_to[1]} **{rupees(t.profit)}** {when}, on sales of **{rupees(t.paid)}**.") + _at_most(t)
        if s.without_bill > 0:
            text += say(f" Isme bina bill ka **{rupees(s.without_bill)}** ka maal bhi hai.", f" That counts goods worth **{rupees(s.without_bill)}** that went without a bill.")
        text += say(" Dukaan ka kharcha isme se nikalna baaki hai.", " Shop expenses are not taken off.")
    elif ask.about == "bills":
        text = say(f"{_cap(when)} **{t.bills}** bill bane, **{rupees(t.paid)}** ke.", f"You made **{t.bills}** {'bill' if t.bills == 1 else 'bills'} {when}, for **{rupees(t.paid)}**.")
    elif s.from_stock:
        text = say(f"{_cap(when)} **{rupees(t.paid)}** ka maal bika, **{num(t.units)}** pieces. Bill nahi bane, yeh stock out se hai.", f"Goods worth **{rupees(t.paid)}** went out {when}, **{num(t.units)}** pieces. There were no bills, so this goes by stock out.")
    else:
        text = say(f"{_cap(when)} **{rupees(t.paid)}** ki bikri hui, **{t.bills}** bill mein.", f"You sold **{rupees(t.paid)}** {when}, on **{t.bills}** {'bill' if t.bills == 1 else 'bills'}.")
        if s.on_credit > 0:
            text += say(f" Isme se **{rupees(s.on_credit)}** udhaar hai.", f" **{rupees(s.on_credit)}** of it is still to be paid.")
        if s.without_bill > 0:
            only_lately = days.start < fact_layer.today() - timedelta(days=fact_layer.MOVES_DAYS)
            text += say(f" Bina bill ke **{rupees(s.without_bill)}** ka maal aur gaya{' (pichle 4 mahine mein)' if only_lately else ''}.", f" Goods worth **{rupees(s.without_bill)}** more went out without a bill{' (in the last 4 months)' if only_lately else ''}.")
    earlier = sums.before(days)
    if earlier is not None and ask.about != "bills":
        past = sums.sales(facts, earlier)
        was = past.total
        now_, then = (t.profit, was.profit) if ask.about == "earned" else (t.paid, was.paid)
        if then > 0 and past.from_stock == s.from_stock:
            text += say(f" {'Kal' if days.name == 'today' else 'Usse pehle'} **{rupees(then)}** {'thi' if ask.about != 'earned' else 'thi'}.", f" {'Yesterday it was' if days.name == 'today' else 'Before that it was'} **{rupees(then)}**.")
    if days.name == "last_month":
        recent = sums.sales(facts, sums.days_for("last_days", 30))
        late = recent.total
        text += "" if recent.from_stock != s.from_stock else say(f" Pichle 30 din mein **{rupees(late.profit if ask.about == 'earned' else late.paid)}**.", f" In the last 30 days: **{rupees(late.profit if ask.about == 'earned' else late.paid)}**.")
    rows = sorted((r for r in s.rows), key=lambda r: r.key, reverse=True)
    body = _per_table(say("Din", "Day") if s.per == "day" else say("Mahina", "Month"), rows, s.per) if len(rows) > 1 else ""
    return Answer(
        text + body, used=used, steps=steps,
        visual=bars(say("Bikri", "Sales"), [(_row_name(r, s.per), r.paid, f"{r.bills} bills", "primary") for r in reversed(rows[:BARS])], "currency") if len(rows) > 1 else None,
        chips=[{"label": say("Sabse zyada kya bika", "What sold most"), "prompt": f"best sellers {_when_asked(days)}"},
               {"label": say("Kamai", "Profit"), "prompt": f"profit {_when_asked(days)}"}],
        actions=[_report(ask.about)],
    )


def only_when_differs(asks: Sequence[Ask]) -> bool:
    """"This month and last month": one question about two times, not two questions."""
    if not 2 <= len(asks) <= 3 or any(a.do != "look" or a.about not in OVER_TIME or a.per or a.rank for a in asks):
        return False
    same = [{k: v for k, v in a.to_dict().items() if k not in {"when", "days"}} for a in asks]
    return all(s == same[0] for s in same) and len({(a.when, a.days) for a in asks}) == len(asks)


def over_time(asks: Sequence[Ask], facts: InventoryFacts) -> Answer:
    """The same figure for two or three times, held against each other."""
    ask = asks[0]
    if who.missing(ask.about) or not facts.bills_loaded:
        return answer(ask, facts)
    customer = ""
    if ask.party:
        customer, choices = names_for(facts).one("customer", ask.party)
        if not customer:
            return which_of("customer", ask.party, choices) if choices else not_here(ask.party, facts, "customer")
    scope = scope_of(ask, facts)
    if scope.stop is not None:
        return scope.stop
    only = sums.Only(frozenset() if scope.whole else frozenset(p.id for p in scope.products), customer)
    times = sorted((sums.days_for(a.when or ("last_days" if a.days else "today"), a.days) for a in asks), key=lambda d: (d.end, d.start), reverse=True)
    if (old := next((d for d in times if sums.too_old(d)), None)) is not None:
        found = answer(next(a for a in asks if a.when != old.name), facts)
        found.text = f"{_too_old(ask.about, old).text} {found.text}"
        return found
    # Half a month against a whole one always looks bad.
    earlier = sums.before(times[0]) if times[0].name in {"this_week", "this_month", "this_year"} and times[1].name == times[0].name.replace("this", "last") else None
    found = sums.held(facts, [*times, *([earlier] if earlier else [])], only)
    totals = [f.total for f in found[: len(times)]]
    value = {"sales": lambda t: t.paid, "earned": lambda t: t.profit, "bills": lambda t: t.bills}[ask.about]
    show = num if ask.about == "bills" else rupees
    noun = {"sales": ("bikri", "sales"), "earned": ("kamai", "profit"), "bills": ("bill", "bills")}[ask.about]
    of = say(f"{joined([p.name for p in scope.products[:2]])} ki ", f" of {joined([p.name for p in scope.products[:2]])}") if scope.named else say(f"{customer} ki ", f" to {customer}") if customer else ""
    amounts = ", ".join(f"{when_text(d)} **{show(value(t))}**" for d, t in zip(times, totals))
    text = _cap(say(f"{of}{noun[0]} {amounts}.", f"{noun[1]}{of}: {amounts}."))
    a, b = value(totals[0]), value(totals[1])
    if earlier is not None:
        b = value(found[-1].total)
        if b:
            text += say(f" {_cap(when_text(times[1]))} is din tak **{show(b)}**.", f" {_cap(when_text(times[1]))} by this day: **{show(b)}**.")
    if earlier is None and len({d.length for d in times[:2]}) > 1 and min(d.length for d in times[:2]) < 28 and ask.about != "bills":
        # A week against a month: what they come to in a day can be held against each other.
        text += say(f" Roz ka dekhein to **{rupees(a / times[0].length)}** aur **{rupees(b / times[1].length)}**.", f" That is **{rupees(a / times[0].length)}** and **{rupees(b / times[1].length)}** a day.")
    elif a != b and b and times[0].name != "today":              # the day is not over
        by = f"{num(round(abs(a - b) / abs(b) * 100))}%"
        text += say(f" Yaani **{by}** {'zyada' if a > b else 'kam'}.", f" So it is **{by}** {'more' if a > b else 'less'}.")
    if ask.about == "earned" and (unsure := next((t for t in totals if not t.sure), None)) is not None:
        text += _at_most(unsure)
    loose = [f.without_bill for f in found[: len(times)]]
    if any(loose) and ask.about != "bills":
        text += say(" Bina bill ke gaya maal: ", " Goods that went without a bill: ") + ", ".join(f"{when_text(d)} **{rupees(n)}**" for d, n in zip(times, loose)) + "."
    body, card = against(say("Bikri", "Sales"), [_cap(when_text(d)) for d in times], [
        (say("Bikri", "Sales"), [t.paid for t in totals], "currency", False),
        *([(say("Bina bill ke", "Without a bill"), loose, "currency", False)] if any(loose) else []),
        (say("Kamai", "Earned"), [None if t.cost_missing and not t.profit else t.profit for t in totals], "currency", False),
        (say("Kitne bike", "Pieces"), [t.units for t in totals], "number", False),
        ("Bills", [t.bills for t in totals], "number", False),
    ])
    return Answer(text + body, used=Counter(bills=sum(t.bills for t in totals)), about=[p.id for p in scope.products[:1]] if scope.named else [], visual=card,
                  steps=[(say("Bills jode", "Added up the sales bills"), " / ".join(when_text(d) for d in times), "compute")],
                  actions=[_report(ask.about)])


def _earned(row: sums.Row, products: Sequence[ProductFact]) -> str:
    p = products[0] if len(products) == 1 and products[0].margin_pct is not None else None
    each = say(f" Ek par **{rupees(p.unit_margin)}** bachte hain.", f" You earn **{rupees(p.unit_margin)}** on one.") if p else ""
    if row.cost_missing and not row.profit or row.at_most and len(products) == 1:
        return each or say(" Kharid rate likha nahi hai, isliye kamai nahi bata sakti.", " No buying price is written down, so I can't tell the profit.")
    text = say(f" Kamai **{rupees(row.profit)}**.", f" You earned **{rupees(row.profit)}** on it.")
    return text + _at_most(row) + each


def _sellers(ask: Ask, facts: InventoryFacts, scope: Scope, days: sums.Days, only: sums.Only, customer: str) -> Answer:
    s = sums.sales(facts, days, only, per="product")
    when = when_text(days)
    earned = ask.about == "earned"
    rows = [r for r in s.rows if r.units > 0]
    if customer:
        due = next(iter(sums.owed_to_shop(facts, customer)), None)
        still = say(f" **{rupees(due.amount)}** lena baaki hai.", f" **{rupees(due.amount)}** is still to be paid.") if due else ""
        if not rows:
            if s.total.paid:
                return Answer(say(f"**{customer}** ke {when} **{rupees(s.total.paid)}** ke bill hain.", f"**{customer}** has bills for **{rupees(s.total.paid)}** {when}.") + still, "prose")
            return Answer(say(f"**{customer}** ne {when} kuch nahi liya.", f"**{customer}** bought nothing {when}.") + still, "prose")
        text = say(f"**{customer}** ne {when} **{rupees(s.total.paid)}** ka maal liya, **{s.total.bills}** bill mein. Sabse zyada **{rows[0].name}**.",
                   f"**{customer}** bought goods for **{rupees(s.total.paid)}** {when}, on **{s.total.bills}** {'bill' if s.total.bills == 1 else 'bills'}. Mostly **{rows[0].name}**.") + still
        return Answer(text + _sale_table(rows), used=Counter(bills=s.total.bills), actions=[{"label": f"Bill {customer}"[:30], "prompt": f"bill {customer}", "icon": "bill"}])
    if ask.about == "slow_sellers":
        sold = {r.key: r for r in rows}
        shelf = [p for p in scope.products if p.quantity > 0]
        never = [p for p in shelf if p.id not in sold]
        if never:
            text = say(f"{some([p.name for p in never])} {when} ek bhi nahi {'bika' if len(never) == 1 else 'bike'}.", f"{some([p.name for p in never])} did not sell at all {when}.")
            rows = sorted(rows, key=lambda r: (r.units, r.name))
            if rows:
                text += say(f" Bikne walon mein sabse kam **{rows[0].name}**: **{rows[0].units}**.", f" Of what sold, **{rows[0].name}** sold least: **{rows[0].units}**.")
            listed = [[f"**{p.name}**", "0", num(p.quantity)] for p in never] + [[f"**{r.name}**", num(r.units), num(q.quantity) if (q := facts.by_id(r.key)) else "-"] for r in rows[:5]]
            return Answer(text + table([say("Cheez", "Product"), say("Bika", "Sold"), say("Bacha", "Left")], listed), used=Counter(products=len(shelf)), items=item_rows(never))
        rows = sorted(rows, key=lambda r: (r.units, r.name))
    elif earned and rows and not any(r.profit for r in rows):
        return _by_margin(ask, facts, scope, "low_profit" if ask.rank == "least" else "high_profit")     # no sale says what the goods had cost
    elif earned:
        rows = sorted(rows, key=lambda r: (r.profit if ask.rank == "least" else -r.profit, r.name))
    else:
        rows = sorted(rows, key=lambda r: (r.units if ask.rank == "least" else -r.units, -r.paid))
    if not rows:
        return Answer(say(f"{_cap(when)} kuch nahi bika{scope.where}.", f"Nothing was sold {when}{scope.where}."), "prose")
    top = rows[0]
    slow = ask.about == "slow_sellers" or ask.rank == "least"
    if earned:
        text = say(f"{_cap(when)} sabse {'kam' if slow else 'zyada'} kamai **{top.name}** se hui{scope.where}: **{rupees(top.profit)}**.", f"**{top.name}** earned you {'least' if slow else 'most'} {when}{scope.where}: **{rupees(top.profit)}**.")
    else:
        text = say(f"**{top.name}** {when} sabse {'kam' if slow else 'zyada'} bika{scope.where}: **{num(top.units)}**, **{rupees(top.paid)}** ke.", f"**{top.name}** sold {'least' if slow else 'most'} {when}{scope.where}: **{num(top.units)}**, for **{rupees(top.paid)}**.")
        by_money = max(rows, key=lambda r: r.paid)
        if not slow and by_money is not top:
            text += say(f" Paise mein **{by_money.name}**: **{rupees(by_money.paid)}**.", f" By money it is **{by_money.name}**: **{rupees(by_money.paid)}**.")
        elif len(rows) > 1 and not slow:
            text += say(f" Phir {joined([r.name for r in rows[1:3]])}.", f" Then {joined([r.name for r in rows[1:3]])}.")
    shown = rows[: ask.top or 10]
    products = [p for p in (facts.by_id(r.key) for r in shown) if p]
    low = next((p for p in products[:3] if p.needs_reorder), None)
    tail, offer, buttons = ordering([low]) if low and not slow else ("", None, [])
    if tail and low:
        tail = say(f" **{low.name}** kam ho raha hai,", f" **{low.name}** is getting low.") + tail
    return Answer(text + tail + _sale_table(shown), items=item_rows(products), used=Counter(bills=s.total.bills) if s.total.bills else Counter(products=len(rows)), offer=offer,
                  actions=buttons, about=[products[0].id] if products else [],
                  visual=bars(say("Bika", "Sold"), [(r.name, r.profit if earned else r.units, rupees(r.paid), "primary") for r in shown], "currency" if earned else "number"))


def _sale_table(rows: Sequence[sums.Row]) -> str:
    earned = [_profit(r) for r in rows]
    known = any(e != "-" for e in earned)
    return table([say("Cheez", "Product"), say("Bika", "Sold"), say("Bikri", "Money"), *([say("Kamai", "Earned")] if known else [])],
                 [[f"**{r.name}**", num(r.units), rupees(r.paid), *([e] if known else [])] for r, e in zip(rows, earned)])


def _per_table(head: str, rows: Sequence[sums.Row], per: str) -> str:
    earned = [_profit(r) for r in rows]
    known = any(e != "-" for e in earned)
    return table([head, say("Bikri", "Sold"), *([say("Kamai", "Earned")] if known else []), "Bills"],
                 [[f"**{_row_name(r, per)}**", rupees(r.paid), *([e] if known else []), str(r.bills)] for r, e in zip(rows, earned)])


def _sales_per(ask: Ask, facts: InventoryFacts, scope: Scope, days: sums.Days, only: sums.Only) -> Answer:
    s = sums.sales(facts, days, only, per=ask.per)
    rows, when, about = [r for r in s.rows if r.units > 0 or r.paid > 0], when_text(days), ask.about
    if not rows:
        return Answer(say(f"{_cap(when)} kuch nahi bika.", f"Nothing was sold {when}."), "prose")
    if ask.per == "place" and not any(r.key for r in rows):
        return Answer(say("Bill par jagah nahi likhi hai, isliye nahi bata sakti ki kahan se zyada bika.", "The bills don't say which place the goods came from, so I can't tell where you sell more."), "prose", used=Counter(bills=s.total.bills))
    figure = {"earned": lambda r: r.profit, "bills": lambda r: r.bills}.get(about, lambda r: r.paid)
    times: Dict[str, int] = {}
    if ask.per == "weekday" and days.length >= 14:
        # Five Mondays against four Tuesdays is not a better Monday. The weeks before the first sale are none.
        first = max(days.start.toordinal(), min(ln.day.toordinal() for ln in [*(ln for i in facts.invoices for ln in i.lines), *facts.loose_sales]))
        last = days.start.toordinal() + days.length
        times = {r.key: max(1, sum(1 for n in range(first, last) if date.fromordinal(n).weekday() == int(r.key))) for r in rows}
    value = lambda r: figure(r) / times.get(r.key, 1)  # noqa: E731
    in_order = ask.per in {"day", "month"} and not ask.rank
    # Those without a name together are not anybody's best customer.
    unnamed = [r for r in rows if not r.key]
    rows = [r for r in rows if r.key]
    rows.sort(key=(lambda r: r.key) if in_order else (lambda r: value(r) if ask.rank == "least" else -value(r)), reverse=in_order)
    rows += unnamed
    best = max(rows, key=value) if in_order else rows[0]
    name = _row_name(best, ask.per)
    amount = num(round(value(best), 1)) if about == "bills" else rupees(value(best))
    side = say("kam", "least") if ask.rank == "least" else say("zyada", "most")
    what = {"earned": say("kamai", "earnings"), "bills": say("bill", "bills")}.get(about, say("bikri", "sales"))
    if times:
        text = say(f"**{name}** ko sabse {side} {what} {'hote hain' if about == 'bills' else 'hoti hai'}, kareeb **{amount}** ek din {'mein' if about == 'bills' else 'ki'}.",
                   f"**{name}** is your {'slowest' if ask.rank == 'least' else 'best'} day{'' if about == 'sales' else ' by ' + what}, about **{amount}** each time.")
    elif about == "bills":
        text = say(f"{_cap(when)} sabse {side} bill **{name}** ke hain: **{amount}**.", f"**{name}** has the {side} bills {when}: **{amount}**.")
    elif ask.per == "customer" and about == "earned":
        text = say(f"{_cap(when)} sabse {side} kamai **{name}** se hui: **{amount}**.", f"You earned {side} from **{name}** {when}: **{amount}**.")
    elif ask.per == "customer":
        text = say(f"{_cap(when)} sabse {side} maal **{name}** ne liya: **{amount}**.", f"**{name}** bought the {side} {when}: **{amount}**.")
    else:
        text = say(f"{_cap(when)} sabse {side} {what} **{name}** {'ko' if ask.per == 'day' else 'mein' if ask.per in ('month', 'category') else 'se' if ask.per == 'place' else 'ki'}: **{amount}**.", f"**{name}** had the {side} {what} {when}: **{amount}**.")
    if about == "earned":
        text += _at_most(s.total)
    shown = rows[: ask.top or ROWS]
    head = {"customer": "Customer", "category": "Category", "supplier": "Supplier", "brand": "Brand", "place": say("Jagah", "Place"), "day": say("Din", "Day"), "weekday": say("Din", "Day"), "month": say("Mahina", "Month")}[ask.per]
    return Answer(
        text + _per_table(head, shown, ask.per), used=Counter(bills=s.total.bills),
        visual=bars(head, [(_row_name(r, ask.per), value(r), f"{r.bills} bills", "primary") for r in (reversed(shown[:BARS]) if in_order else shown)], "number" if about == "bills" else "currency"),
    )


def _buyers(ask: Ask, facts: InventoryFacts, scope: Scope, days: sums.Days, only: sums.Only) -> Answer:
    s = sums.sales(facts, days, only, per="customer")
    rows, when = [r for r in s.rows if r.units > 0], when_text(days)
    named = [r for r in rows if r.key]
    what = joined([p.name for p in scope.products[:3]]) if scope.named else say("maal", "goods") + scope.where
    if not rows:
        return Answer(say(f"{_cap(when)} {what} kisi ne nahi liya.", f"Nobody bought {what} {when}."), "prose")
    named.sort(key=lambda r: -r.units)
    text = say(f"{some([r.name for r in named], people=True)} ne {when} {what} liya.", f"{some([r.name for r in named], people=True)} bought {what} {when}.") if named else say(f"{what} {when} bika, par bill par kisi ka naam nahi hai.", f"{what} was sold {when}, but with no customer's name on the bill.")
    return Answer(text + table(["Customer", say("Kitne", "How many"), say("Bikri", "Money")], [[f"**{_row_name(r, 'customer')}**", num(r.units), rupees(r.paid)] for r in [*named, *(r for r in rows if not r.key)]]),
                  used=Counter(bills=s.total.bills), about=[p.id for p in scope.products[:1]])


# ---------------------------------------------------------------------------
# Who has to pay
# ---------------------------------------------------------------------------


def _late(d: sums.Due) -> str:
    return say(f"{d.days_late} din late", f"{d.days_late} days late") if d.days_late else say("time baaki hai", "not late")


def _owed(ask: Ask, facts: InventoryFacts, scope: Scope) -> Answer:
    if not facts.bills_loaded:
        return Answer(say("Bills abhi khul nahi rahe. Thodi der mein phir poochiye.", "I can't open your bills right now. Please ask again in a moment."), "prose")
    names = names_for(facts)
    if ask.party:
        customer, choices = names.one("customer", ask.party)
        if choices and not ask.amount:
            # Two called Ramesh: what each of them owes says more than "which one?".
            found = [d for d in sums.owed_to_shop(facts) if d.party in choices]
            if not found:
                return Answer(say(f"Kisi **{ask.party}** se kuch lena baaki nahi hai.", f"No **{ask.party}** owes you anything."), "prose", used=Counter(customers=len(choices)))
            return _owed_by(found, replace(ask, party=""))
        if not customer:
            return which_of("customer", ask.party, choices) if choices else not_here(ask.party, facts, "customer")
        found = sums.owed_to_shop(facts, customer)
        if not found:
            return Answer(say(f"**{customer}** se kuch lena baaki nahi hai.", f"**{customer}** owes you nothing."), "prose", used=Counter(customers=1))
        d = found[0]
        text = say(f"**{d.party}** se **{rupees(d.amount)}** lena hai", f"**{d.party}** owes you **{rupees(d.amount)}**")
        if d.late and d.late < d.amount:
            text += say(f", **{rupees(d.late)}** late ho chuka.", f", **{rupees(d.late)}** of it late.")
        elif d.late:
            text += say(f", **{d.days_late}** din se late.", f", **{d.days_late}** days late.")
        else:
            text += say(". Abhi late nahi hai.", ". It is not late yet.")
        if ask.amount:
            left = d.amount - ask.amount
            text = say(f"**{d.party}** **{rupees(ask.amount)}** de dein to **{rupees(max(0, left))}** bachega.", f"If **{d.party}** pays **{rupees(ask.amount)}**, **{rupees(max(0, left))}** is left.")
        return Answer(
            text + say(" Yaad dila doon?", " Shall I send a reminder?") + table(["Bill", say("Baaki", "Left to pay"), say("Kab dena tha", "Due")], [[b.number or b.id, rupees(b.owing), (f"{fact_layer.local_day(b.due):%d %b}" if b.due else "-") + (f", {b.days_late()} " + say("din late", "days late") if b.days_late() else "")] for b in d.bills]),
            used=Counter(bills=len(d.bills)), offer=Ask(do="remind", party=d.party),
            actions=[{"label": f"Remind {d.party}"[:32], "prompt": f"remind {d.party} to pay", "icon": "remind"}, {"label": "Record payment", "prompt": f"record a payment from {d.party}", "icon": "payment"}],
        )
    found = sums.owed_to_shop(facts, late_only=ask.late)
    found = [d for d in found if _between(ask, d.late if ask.late else d.amount)] if ask.above or ask.below else found
    if ask.rank == "least":
        found = list(reversed(found))
    if not found:
        checked = sum(1 for i in facts.invoices if i.is_sale)
        text = say("Koi payment late nahi hai." if ask.late else "Kisi se kuch lena baaki nahi hai.", "Nobody is late to pay." if ask.late else "Nobody owes you anything.")
        return Answer(text if checked else text + say(" Abhi app mein koi bill nahi hai.", " There are no bills in the app yet."), "prose", used=Counter(bills=checked))
    return _owed_by(found, ask)


def _owed_by(found: Sequence[sums.Due], ask: Ask) -> Answer:
    """What several people owe."""
    amount = sum(d.late if ask.late else d.amount for d in found)
    first = found[0]
    of = lambda d: d.late if ask.late else d.amount  # noqa: E731
    if len(found) == 1:
        text = say(f"**{first.party}** se **{rupees(of(first))}** lena hai.", f"**{first.party}** owes you **{rupees(of(first))}**.")
    else:
        text = say(f"**{len(found)}** logon se **{rupees(amount)}** lena hai{', late ho chuka' if ask.late else ''}. Sabse zyada **{first.party}** se: **{rupees(of(first))}**.",
                   f"**{len(found)}** people owe you **{rupees(amount)}**{' that is late' if ask.late else ''}. {'Least' if ask.rank == 'least' else 'Most'} is **{first.party}**: **{rupees(of(first))}**.")
    late = sum(d.late for d in found)
    if late and not ask.late:
        text += say(f" **{rupees(late)}** late ho chuka hai.", f" **{rupees(late)}** of it is late.")
    latest = max(found, key=lambda d: (d.days_late, d.amount))
    text += say(f" **{latest.party}** ko yaad dila doon?", f" Shall I remind **{latest.party}**?")
    rows = found[: ask.top] if ask.top else found
    return Answer(
        text + table(["Customer", say("Lena hai", "Owes"), say("Kab se", "How late")], [[f"**{d.party}**", rupees(of(d)), _late(d)] for d in rows]),
        used=Counter(bills=sum(len(d.bills) for d in found)), offer=Ask(do="remind", party=latest.party),
        actions=[{"label": f"Remind {latest.party}"[:32], "prompt": f"remind {latest.party} to pay", "icon": "remind"}, {"label": "Record payment", "prompt": f"record a payment from {first.party}", "icon": "payment"}],
        visual=bars(say("Kitna lena hai", "Who owes how much"), [(d.party, of(d), _late(d), "danger" if d.days_late else "primary") for d in rows], "currency"),
        steps=[("Added up what is still unpaid", f"{sum(len(d.bills) for d in found)} bills", "compute")],
    )


def _i_owe(ask: Ask, facts: InventoryFacts, scope: Scope) -> Answer:
    if not facts.bills_loaded:
        return Answer(say("Bills abhi khul nahi rahe. Thodi der mein phir poochiye.", "I can't open your bills right now. Please ask again in a moment."), "prose")
    if not sums.has_purchase_bills(facts):
        return Answer(say("Yeh nahi bata sakti: app mein koi purchase bill nahi hai. Supplier ke bill likhiye, phir bataungi kisko kitna dena hai.",
                          "I can't tell: there are no purchase bills in the app. Add your suppliers' bills and I will know whom you have to pay."), "prose",
                      actions=[{"label": "Suppliers", "open": "vendors", "icon": "open"}])
    supplier = ""
    if ask.supplier or ask.party:
        supplier, choices = names_for(facts).one("supplier", ask.supplier or ask.party)
        if not supplier:
            return which_of("supplier", ask.supplier or ask.party, choices) if choices else not_here(ask.supplier or ask.party, facts, "supplier")
    found = sums.owed_by_shop(facts, supplier)
    if not found:
        return Answer(say(f"**{supplier}** ko kuch dena baaki nahi hai." if supplier else "Kisi supplier ko kuch dena baaki nahi hai.", f"You owe **{supplier}** nothing." if supplier else "You don't owe any supplier."), "prose")
    amount, first = sum(d.amount for d in found), found[0]
    text = say(f"**{first.party}** ko **{rupees(first.amount)}** dena hai.", f"You have to pay **{first.party}** **{rupees(first.amount)}**.") if len(found) == 1 else say(
        f"**{len(found)}** suppliers ko **{rupees(amount)}** dena hai. Sabse zyada **{first.party}** ko: **{rupees(first.amount)}**.", f"You have to pay **{len(found)}** suppliers **{rupees(amount)}**. Most is **{first.party}**: **{rupees(first.amount)}**.")
    return Answer(text + table(["Supplier", say("Dena hai", "To pay"), say("Kab se", "How late")], [[f"**{d.party}**", rupees(d.amount), _late(d)] for d in found]), used=Counter(bills=sum(len(d.bills) for d in found)))


# ---------------------------------------------------------------------------
# What came in, and what was spent
# ---------------------------------------------------------------------------


def _came_in(ask: Ask, facts: InventoryFacts, scope: Scope) -> Answer:
    days = sums.days_for(ask.when or ("last_days" if scope.named else "today"), ask.days or 30)
    if days.start < fact_layer.today() - timedelta(days=fact_layer.MOVES_DAYS):
        # Goods that came in are not read any further back, and "none this year" would not be true.
        days = sums.days_for("last_days", fact_layer.MOVES_DAYS)
    rows, when = sums.came_in(facts, days, sums.Only() if scope.whole else sums.of_products(scope.products)), when_text(days)
    used = Counter(products=len(rows) or len(scope.products))
    if not rows:
        what = joined([p.name for p in scope.products[:3]]) if scope.named else say("koi maal", "goods") + scope.where
        text = say(f"{_cap(when)} {what} aane ki entry nahi hai.", f"No {what} arrived {when}, going by what is written down.")
        last = max((a.day for a in facts.arrivals if scope.named and a.product_id in {p.id for p in scope.products}), default=None)
        if last is not None:
            text += say(f" Pichli baar **{last:%d %b}** ko aaya tha.", f" The last time was **{last:%d %b}**.")
        if scope.named and len(scope.products) == 1:
            p = scope.products[0]
            text += say(f" **{num(p.quantity)}** bache hain", f" **{num(p.quantity)}** are left") + (say(f", kareeb **{days_text(p.days_of_supply)}** ke liye.", f", enough for about **{days_text(p.days_of_supply)}**.") if p.sells and p.quantity > 0 else ".")
        return Answer(text, "prose", used=used, about=[p.id for p in scope.products[:1]] if scope.named else [])
    if len(rows) == 1:
        text = say(f"{_cap(when)} **{num(rows[0].units)} {rows[0].name}** aaye.", f"**{num(rows[0].units)} {rows[0].name}** arrived {when}.")
    else:
        text = say(f"{_cap(when)} **{len(rows)}** cheezein aayi: {some([r.name for r in rows])}.", f"**{len(rows)}** products arrived {when}: {some([r.name for r in rows])}.")
    return Answer(text + (table([say("Cheez", "Product"), say("Aaye", "Came in")], [[f"**{r.name}**", num(r.units)] for r in rows]) if len(rows) > 1 else ""), used=used, about=[r.key for r in rows[:5]])


_HOW = {"cash": "Cash", "upi": "UPI", "card": "Card", "bank": "Bank", "bank_transfer": "Bank", "bankTransfer": "Bank", "cheque": "Cheque"}


def _paid_in(ask: Ask, facts: InventoryFacts) -> Answer:
    if not facts.bills_loaded:
        return Answer(say("Bills abhi khul nahi rahe. Thodi der mein phir poochiye.", "I can't open your bills right now. Please ask again in a moment."), "prose")
    customer = ""
    if ask.party:
        customer, choices = names_for(facts).one("customer", ask.party)
        if not customer:
            return which_of("customer", ask.party, choices) if choices else not_here(ask.party, facts, "customer")
    days = sums.days_for(ask.when or ("last_days" if customer else "today"), ask.days or 30)
    found, when = sums.paid_in(facts, days, customer), when_text(days)
    if not found:
        due = next(iter(sums.owed_to_shop(facts, customer)), None) if customer else None
        still = say(f" Unse **{rupees(due.amount)}** lena baaki hai.", f" They still owe **{rupees(due.amount)}**.") if due else ""
        return Answer(say(f"{_cap(when)} {f'**{customer}** ka ' if customer else ''}koi payment nahi likha hai.", f"No payment {f'from **{customer}** ' if customer else ''}is written down {when}.") + still, "prose")
    by: Counter = Counter()
    for p in found:
        by[_HOW.get(p.how, p.how.title() or "Cash")] += p.amount
    ways = ", ".join(f"{how} **{rupees(amount)}**" for how, amount in by.most_common())
    amount = sum(p.amount for p in found)
    text = say(f"{_cap(when)} {f'**{customer}** se ' if customer else ''}**{rupees(amount)}** mile", f"You got **{rupees(amount)}** {f'from **{customer}** ' if customer else ''}{when}") + (f": {ways}." if len(by) > 1 else say(f", sab {next(iter(by))}.", f", all by {next(iter(by))}."))
    return Answer(text + table([say("Din", "Day"), "Customer", say("Kitna", "How much"), say("Kaise", "How")], [[f"{p.day:%d %b}", p.party or say("Bina naam ke", "Walk-in"), rupees(p.amount), _HOW.get(p.how, p.how.title() or "Cash")] for p in found]),
                  used=Counter(payments=len(found)), actions=[{"label": "Payments", "open": "paymentsLedger", "icon": "open"}])


def _spent(ask: Ask, facts: InventoryFacts) -> Answer:
    if facts.expenses is None:
        return Answer(say("Kharche abhi khul nahi rahe. Thodi der mein phir poochiye.", "I can't open your expenses right now. Please ask again in a moment."), "prose")
    days = sums.days_for(ask.when or "this_month", ask.days or 30)
    rows, when = sums.spent(facts, days), when_text(days)
    if ask.words:
        named = [r for r in rows if expenses.alike(ask.words, r.name)]
        if not named and rows:
            return Answer(say(f"{_cap(when)} **{ask.words}** par koi kharcha nahi likha hai.", f"No expense on **{ask.words}** is written down {when}."), "prose", used=Counter(expenses=sum(r.units for r in rows)), actions=[{"label": "Expenses", "open": "expenses", "icon": "open"}])
        rows = named
    if not rows:
        return Answer(say(f"{_cap(when)} koi kharcha nahi likha hai.", f"No expense is written down {when}."), "prose", actions=[{"label": "Expenses", "open": "expenses", "icon": "open"}])
    amount, first = sum(r.paid for r in rows), rows[0]
    text = say(f"{_cap(when)} **{rupees(amount)}** kharch hue", f"You spent **{rupees(amount)}** {when}") + (say(f", sabse zyada {first.name}: **{rupees(first.paid)}**.", f", most on {first.name.lower()}: **{rupees(first.paid)}**.") if len(rows) > 1 else say(f", {first.name} par.", f", on {first.name.lower()}."))
    return Answer(text + (table([say("Kis par", "For"), say("Kitna", "How much")], [[f"**{r.name}**", rupees(r.paid)] for r in rows]) if len(rows) > 1 else ""),
                  used=Counter(expenses=sum(r.units for r in rows)), visual=bars(say("Kharcha", "Spent"), [(r.name, r.paid, "", "primary") for r in rows], "currency"), actions=[{"label": "Expenses", "open": "expenses", "icon": "open"}])


# ---------------------------------------------------------------------------
# The shop as a whole
# ---------------------------------------------------------------------------


def _overview(ask: Ask, facts: InventoryFacts, scope: Scope) -> Answer:
    if not facts.products:
        return _products(ask, facts, scope)
    out, low, buy = facts.out_of_stock, facts.low_stock, facts.needs_reorder
    w = sums.worth(facts.products)
    lines, metrics = [], []
    if who.may(*who.BILLS) and facts.bills_loaded:
        today, before = sums.sales(facts, sums.days_for("today")).total, sums.sales(facts, sums.days_for("yesterday")).total
        lines.append(say(f"Aaj **{rupees(today.paid)}** ki bikri hui" + (f", kal **{rupees(before.paid)}** thi." if before.paid else "."), f"You sold **{rupees(today.paid)}** today" + (f", and **{rupees(before.paid)}** yesterday." if before.paid else ".")))
        due = sum(d.amount for d in sums.owed_to_shop(facts))
        metrics += [{"label": say("Aaj ki bikri", "Sold today"), "value": round(today.paid, 2), "format": "currency", "tone": "primary"},
                    {"label": say("Lena hai", "Owed to you"), "value": round(due, 2), "format": "currency", "tone": "warning" if due else "neutral"}]
    lines.append(say(f"**{len(out)}** {cheez(len(out))} khatam, **{len(low)}** kam {'hai' if len(low) == 1 else 'hain'}.", f"**{len(out)}** {'product is' if len(out) == 1 else 'products are'} finished and **{len(low)}** low.") if out or low else say("Kuch bhi kam nahi hai.", "Nothing is running low."))
    offer = None
    if buy:
        lines.append(say(f"Pehle **{buy[0].suggested_reorder_qty} {buy[0].name}** mangwaiye.", f"First order **{buy[0].suggested_reorder_qty} {buy[0].name}**."))
        offer = _order_of(buy[0])
    metrics += [{"label": say("Maal", "Stock worth"), "value": round(w["selling"], 2), "format": "currency", "tone": "neutral"},
                {"label": say("Mangwana hai", "To buy"), "value": len(buy), "format": "count", "tone": "warning" if buy else "success"}]
    return Answer(" ".join(lines), used=Counter(products=len(facts.products)), offer=offer, visual={"type": "metrics", "title": say("Dukaan ka haal", "Your shop now"), "subtitle": say(f"{len(facts.products)} cheezein", f"{len(facts.products)} products"), "metrics": metrics},
                  chips=[{"label": say("Kya mangwana hai", "What to buy"), "prompt": "what should i order"}, {"label": say("Kisse lena hai", "Who owes me"), "prompt": "who owes me money"}])


def _order_of(p: ProductFact) -> Optional[Ask]:
    """What a yes to "first order this one" means, for somebody who may order."""
    return Ask(do="order", things=[Thing(p.name, p.suggested_reorder_qty)]) if who.may(*who.ORDER) else None


def _grow(ask: Ask, facts: InventoryFacts, scope: Scope) -> Answer:
    """The few things worth doing, from the figures of the shop, or of the part that is asked about."""
    ids = {p.id for p in scope.products}
    buy = [p for p in facts.needs_reorder if p.id in ids]
    stuck = [p for p in facts.not_selling() if p.id in ids] if facts.history_is_reliable else []
    loss = [p for p in facts.at_a_loss if p.id in ids]
    soon = [b for b in facts.expiring() if b.product_id in ids]
    todo: List[Tuple[str, str]] = []
    if buy:
        todo.append((say("Khatam hone wala maal bhariye", "Fill what is running out"), say(f"**{len(buy)}** {cheez(len(buy))}. Pehle **{buy[0].name}**", f"**{len(buy)}** {'product' if len(buy) == 1 else 'products'}. First **{buy[0].name}**")))
    if soon:
        todo.append((say("Jo jaldi expire hoga, pehle bechiye", "Sell first what expires soon"), say(f"**{soon[0].product_name}**, **{days_text(soon[0].days_until_expiry() or 0)}** baaki", f"**{soon[0].product_name}**, **{days_text(soon[0].days_until_expiry() or 0)}** left")))
    if stuck:
        held = sum(p.cost_value for p in stuck)
        todo.append((say("Ruka hua maal nikaliye", "Clear what does not sell"), (say(f"**{rupees(held)}** phansa hai. ", f"**{rupees(held)}** is stuck. ") if held else "") + say(f"Pehle **{stuck[0].name}**", f"First **{stuck[0].name}**")))
    if loss:
        todo.append((say("Rate theek kijiye", "Put prices right"), say(f"**{loss[0].name}** nuksaan mein bik raha hai", f"**{loss[0].name}** sells below what it costs")))
    late = [d for d in sums.owed_to_shop(facts) if d.late] if scope.whole and who.may(*who.BILLS) else []
    if late:
        todo.append((say("Udhaar wapas lijiye", "Collect late payments"), say(f"**{rupees(sum(d.late for d in late))}** late hai. Pehle **{late[0].party}**", f"**{rupees(sum(d.late for d in late))}** is late. First **{late[0].party}**")))
    best = max((p for p in scope.products if p.sells and p.quantity > 0 and p.margin_pct is not None and p.unit_margin > 0), key=lambda p: p.unit_margin, default=None)
    if best is not None:
        todo.append((say("Jisme zyada bachta hai, use saamne rakhiye", "Put in front what earns most"), say(f"**{best.name}**: ek par **{rupees(best.unit_margin)}**", f"**{best.name}**: **{rupees(best.unit_margin)}** on each")))
    if not facts.history_is_reliable:
        todo.append((say("Har bikri likhiye", "Write down every sale"), say("Tab bata paungi kya bikta hai aur kya nahi", "Then I can tell you what sells and what does not")))
    if not todo:
        return Answer(say("Sab achha chal raha hai. Jo sabse zyada bikta hai, use kabhi khatam mat hone dijiye.", "All looks good. Never let your best sellers finish."), "prose", chips=[{"label": "Best sellers", "prompt": "best sellers"}])
    first = todo[0][0][:1].lower() + todo[0][0][1:]
    lead = say(f"Kamai badhane ke liye{scope.where}: {first}. {todo[0][1]}.", f"To earn more{scope.where}: {first}. {todo[0][1]}.")
    offer = _order_of(buy[0]) if buy else None
    return Answer(lead + table([say("Kya karein", "What to do"), say("Kaise", "How")], [[f"**{n}. {a}**", b] for n, (a, b) in enumerate(todo, 1)]), used=Counter(products=len(scope.products)), offer=offer)


def _on_order(ask: Ask, facts: InventoryFacts, scope: Scope) -> Answer:
    rows = [p for p in scope.products if p.on_the_way > 0]
    if not rows:
        return Answer(say("Abhi koi maal aana baaki nahi hai.", "Nothing is on its way right now."), "prose")
    return Answer(say(f"{some([p.name for p in rows])} aana baaki hai.", f"{some([p.name for p in rows])} {'is' if len(rows) == 1 else 'are'} still to come.") + table([say("Cheez", "Product"), say("Aana hai", "To come"), "Supplier"], [[f"**{p.name}**", num(p.on_the_way), p.vendor_name or "-"] for p in rows]),
                  used=Counter(products=len(rows)), actions=[{"label": "Purchase orders", "open": "purchaseOrders", "icon": "open"}])


def _setup(ask: Ask, facts: InventoryFacts, scope: Scope) -> Answer:
    def listed(names: List[str]) -> str:
        return (", ".join(names[:8]) + (f" +{len(names) - 8}" if len(names) > 8 else "")) or "-"

    rows = [[say("Cheezein", "Products"), str(len(facts.products))], [say("Jagah", "Places"), listed(facts.known_locations)], ["Categories", listed(facts.category_names)],
            ["Suppliers", listed(facts.supplier_names)], ["Customers", str(len(facts.customer_names))]]
    return Answer(say(f"**{len(facts.products)}** cheezein, **{len(facts.category_names)}** category, **{len(facts.known_locations)}** jagah.", f"You have **{len(facts.products)}** products in **{len(facts.category_names)}** categories and **{len(facts.known_locations)}** places.") + table(["", ""], rows), used=Counter(products=len(facts.products)))


# ---------------------------------------------------------------------------
# A sum at the counter
# ---------------------------------------------------------------------------


def _sum(ask: Ask, facts: InventoryFacts) -> Answer:
    names, rows, total = names_for(facts), [], 0.0
    for at, thing in enumerate(ask.things):
        found = names.find(thing.name)
        if found.status != "one":
            return not_here(thing.name, facts) if found.status in {"none", "maybe"} else Answer(
                say(f"Kaunsa **{thing.name}**?", f"Which **{thing.name}**?"), "clarification", slot=f"thing:{at}",
                options=[{"name": p.name, "barcode": p.barcode, "stock": p.quantity} for p in found.products[:6]])
        p, n = found.products[0], thing.qty or 1
        rows.append((p, n))
        total += p.selling_price * n
    if not rows:
        return Answer(say("Kya kya liya? Jaise: *2 Dolo aur 1 Volini kitna hua*.", "What did they take? Like: *how much for 2 Dolo and 1 Volini*."), "clarification")
    text = say(f"**{rupees(total)}** hua.", f"That comes to **{rupees(total)}**.")
    if ask.amount:
        back = ask.amount - total
        text += say(f" **{rupees(ask.amount)}** mein se **{rupees(back)}** wapas dijiye." if back >= 0 else f" **{rupees(-back)}** aur lena hai.", f" Give back **{rupees(back)}** from **{rupees(ask.amount)}**." if back >= 0 else f" You need **{rupees(-back)}** more.")
    return Answer(text + (table([say("Cheez", "Product"), say("Kitne", "How many"), "Rate", say("Kul", "Comes to")], [[f"**{p.name}**", num(n), rupees(p.selling_price), rupees(p.selling_price * n)] for p, n in rows]) if len(rows) > 1 or rows[0][1] > 1 else ""),
                  used=Counter(products=len(rows)), about=[p.id for p, _ in rows[:1]], actions=[{"label": "Make a bill", "prompt": "make a bill for " + " and ".join(f"{int(n)} {p.name}" for p, n in rows), "icon": "bill"}])


# ---------------------------------------------------------------------------
# Which of these a form asks for
# ---------------------------------------------------------------------------

_NEEDS_BILLS = {"sales", "earned", "best_sellers", "slow_sellers", "bills", "buyers"}


def answer(ask: Ask, facts: InventoryFacts) -> Answer:
    """The answer to one question."""
    if ask.do == "sum":
        return _sum(ask, facts)
    about = ask.about or ("details" if ask.things else "owed" if ask.party else "overview")
    if missing := who.missing("cost" if about == "worth" and ask.buying else about):
        return Answer(say(*NOT_FOR_YOU[missing]), "prose")
    if about in {"owed", "i_owe"}:
        return (_owed if about == "owed" else _i_owe)(ask, facts, Scope(facts.products))
    if about in {"paid_in", "spent"}:
        return (_paid_in if about == "paid_in" else _spent)(ask, facts)
    scope = scope_of(ask, facts)
    if scope.stop is not None:
        return scope.stop
    if about in {"low", "out", "to_buy", "not_selling", "too_much"} and scope.named and len(scope.products) == 1:
        # "Is Dolo running low?" wants to hear about Dolo either way.
        return _one(Ask(about="stock" if about in {"low", "out"} else "days_left"), facts, scope.products[0], scope)
    if about in {"low", "out", "to_buy", "not_selling", "too_much", "products", "count_products"} and ask.per in {"category", "supplier", "place", "brand"}:
        return _by_group(ask, facts, scope, about)
    found = _answer(about, ask, facts, scope)
    found.text = scope.lead + found.text
    return found


def _answer(about: str, ask: Ask, facts: InventoryFacts, scope: Scope) -> Answer:
    if about in _NEEDS_BILLS:
        return _sales(ask, facts, scope)
    simple: Dict[str, Callable[[], Answer]] = {
        "low": lambda: _low(ask, facts, scope), "out": lambda: _low(ask, facts, scope, only_out=True), "to_buy": lambda: _to_buy(ask, facts, scope),
        "finish_first": lambda: _finish_first(ask, facts, scope), "not_selling": lambda: _not_selling(ask, facts, scope), "too_much": lambda: _too_much(ask, facts, scope),
        "expiring": lambda: _expiring(ask, facts, scope), "expired": lambda: _expiring(ask, facts, scope, already=True),
        "loss": lambda: _by_margin(ask, facts, scope, "loss"), "low_profit": lambda: _by_margin(ask, facts, scope, "low_profit"), "high_profit": lambda: _by_margin(ask, facts, scope, "high_profit"),
        "costliest": lambda: _by_price(ask, facts, scope, True), "cheapest": lambda: _by_price(ask, facts, scope, False),
        "products": lambda: _products(ask, facts, scope), "count_products": lambda: _products(ask, facts, scope),
        "overview": lambda: _overview(ask, facts, scope), "grow": lambda: _grow(ask, facts, scope), "on_order": lambda: _on_order(ask, facts, scope), "came_in": lambda: _came_in(ask, facts, scope), "setup": lambda: _setup(ask, facts, scope),
    }
    return simple[about]() if about in simple else _figure(ask, facts, scope)
