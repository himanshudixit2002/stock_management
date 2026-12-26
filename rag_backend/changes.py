"""Requests to change something: what is missing, the card, and doing it after a yes.

    a form -> something missing? one question, with answers to tap
           -> cannot be done?    why
           -> otherwise          a card with what is now and what will be

Nothing is changed by any of that. A yes runs exactly the card that was shown, once,
if the person is allowed to. Payments, prices and the like are done by the app
(``actions.py``); stock, orders and new products can be done here, for the older apps
too.
"""

from __future__ import annotations

import json
import re
from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Sequence, Tuple

import actions
import hearing
import language
import persona
import units
import who
import writes
from actions import Card, Missing, Refuse, options_of
from answers import joined, num, rupees, say, some
from asks import IN_APP, STOCK, Ask, Thing, ask_from
from facts import InventoryFacts, ProductFact
from names import names_for
from spoken_numbers import spoken_numbers

# A question that waits for its answer, in ``pending.py``.
QUESTION = "__ask__"
MANY = "__bulk__"
MOST_PRODUCTS = 200
MOST_TRIES = 2

# What each change needs, by the names the app uses. The server writes past the
# database's own rules, so nothing here may be looked over.
# What each change needs, as in the app: a delivery, a sale and a corrected count are three things.
NEEDS = {
    "stock_in": "canStockIn", "stock_out": "canStockOut", "order": "canCreatePurchaseOrders", "move": "canTransfer",
    "count": "canAdjustStock", "limit": "canEditProducts", "new_product": "canAddProducts",
}
# The feature it is part of, where a shop can be without it. The app's own changes say theirs
# themselves (``Action.feature``).
FEATURE = {"stock_in": "stockIn", "stock_out": "stockOut", "order": "purchaseOrders", "move": "transfer", "count": "adjust"}
_SHOWN = {
    "canAddProducts": "Add Products", "canEditProducts": "Edit Products", "canAdjustStock": "Correct stock", "canStockIn": "Goods came in", "canStockOut": "Stock Out",
    "canCreatePurchaseOrders": "Create Purchase Orders", "canTransfer": "Transfer Stock", "canViewInvoices": "View Invoices",
}
_TOOL = {"stock_in": "update_stock", "stock_out": "update_stock", "order": "create_purchase_order", "move": "transfer_stock",
         "count": "audit_inventory", "limit": "set_reorder_threshold", "new_product": "create_product"}
# Words for many pieces together. How many is only known when the shop has said so.

@dataclass
class Reply:
    """What a request came to: a card, a question, or a no."""

    text: str
    pending: Optional[Dict[str, Any]] = None
    options: Optional[List[Dict[str, Any]]] = None
    kind: str = "prose"                  # preview | clarification | prose
    about: List[str] = field(default_factory=list)
    chips: List[Dict[str, str]] = field(default_factory=list)


def allowed(permission: str, permissions: Any) -> bool:
    if permissions is None:
        return False
    return "*" in permissions or not permission or permission in permissions


def not_allowed(permission: str, does: str = "") -> Reply:
    name = _SHOWN.get(permission) or re.sub(r"(?<=[a-z])(?=[A-Z])", " ", permission.removeprefix("can"))
    return Reply(say(f"Aapko iski ijazat nahi hai. Admin se **{name}** chalu karvaiye.",
                     f"You are not allowed to {does or 'do this'}. Ask an admin to turn on **{name}** for you."))


def question(ask: Ask, slot: str, text: str, options: Optional[List[Dict[str, Any]]] = None, tries: int = 0) -> Reply:
    return Reply(text, {"tool": QUESTION, "form": ask.to_dict(), "slot": slot, "options": options or [], "question": text, "tries": tries},
                 options or None, "clarification")


# ---------------------------------------------------------------------------
# From a form to a card
# ---------------------------------------------------------------------------


def settle(ask: Ask, facts: InventoryFacts, permissions: Any, app_can: bool, tries: int = 0) -> Reply:
    """The card for [ask], or what stands in its way."""
    feature = actions.BY_NAME[IN_APP[ask.do]].feature if ask.do in IN_APP else FEATURE.get(ask.do, "")
    if feature in facts.closed:
        return Reply(say("Yeh abhi band hai, isliye main yeh nahi kar sakti. Zaroorat ho to support se poochiye.",
                         "This is switched off for now, so I can't do it. Ask support if you need it."))
    if ask.do in IN_APP:
        reply = _in_app(ask, facts, permissions, app_can)
    else:
        needed = NEEDS[ask.do]
        if not allowed(needed, permissions):
            return not_allowed(needed)
        reply = {"move": _move, "count": _count, "limit": _limit, "new_product": _new_product}.get(ask.do, _stock)(ask, facts)
    if reply.pending is not None:
        reply.pending.setdefault("form", ask.to_dict())
        reply.pending["tries"] = tries
    return reply


def _in_app(ask: Ask, facts: InventoryFacts, permissions: Any, app_can: bool) -> Reply:
    action = actions.BY_NAME[IN_APP[ask.do]]
    if not app_can:
        return Reply(say("Iske liye app update kijiye, phir main yeh kar paungi.", "Update the app and I can do this for you."))
    if not allowed(action.permission, permissions):
        return Reply(say("Aapko iski ijazat nahi hai. Admin **Settings, Team** mein chalu kar sakte hain.", f"You are not allowed to {action.does}. An admin can turn it on for you in Settings, Team."))
    if not allowed(action.also, permissions):
        return not_allowed(action.also, action.does)
    outcome = action.settle(ask, facts, allowed("canViewInvoices", permissions))
    if isinstance(outcome, Refuse):
        return Reply(outcome.text)
    if isinstance(outcome, Missing):
        return question(ask, outcome.slot, outcome.text, outcome.options)
    said = persona.card(action.name, outcome.args, outcome.title, language.is_hinglish(""))
    return _card(ask, action.name, outcome, said, action.confirm, runs="app")


def _card(ask: Ask, tool: str, card: Card, said: str, confirm: str, **more: Any) -> Reply:
    """[card] as the app shows it, under the sentence that asks for the yes.

    The app shows every field on the card itself. Only the card for many products at
    once has room for nothing but the products, so the rest is said above it.
    """
    text = said
    if tool == MANY and card.fields:
        text += "\n\n" + "\n".join(f"- {label}: {value}" for label, value in card.fields)
    pending = {
        "tool": tool, "title": card.title, "confirm_label": card.confirm or confirm, "args": card.args, "targets": card.targets,
        "fields": [{"label": label, "value": str(value)} for label, value in card.fields], "warning": card.warning, "form": ask.to_dict(), **more,
    }
    return Reply(text, pending, None, "preview")


# ---------------------------------------------------------------------------
# Stock in, stock out, orders
# ---------------------------------------------------------------------------


def _stock(ask: Ask, facts: InventoryFacts) -> Reply:
    hi = language.is_hinglish("")
    op = {"stock_in": "in", "stock_out": "out"}.get(ask.do, "order")
    if ask.every and ask.things and not (ask.category or ask.supplier):
        _all_of(ask, facts, op)
    if ask.every or not ask.things and (ask.category or ask.supplier):
        return _group(ask, facts, op)
    if not ask.things:
        likely = facts.needs_reorder if op == "order" else sorted(facts.products, key=lambda p: -p.units_out_window)
        return question(ask, "things", persona.ask_product(op, int(ask.amount) or None, hi), options_of(likely[:4]))
    names = names_for(facts)
    lines: List[Tuple[ProductFact, int]] = []
    said_as: Dict[str, str] = {}
    for at, thing in enumerate(ask.things):
        found = names.find(thing.name)
        if found.status == "none":
            reply = question(ask, f"thing:{at}", persona.not_found(thing.name, hi))
            if op != "out":
                n = f" {num(thing.qty)}" if thing.qty else ""
                reply.chips = [{"label": say("Nayi cheez hai", "It is a new product"), "prompt": f"add new product {thing.name}{n and ',' + n + ' pieces'}"}]
            return reply
        if found.status == "maybe":
            return question(ask, f"thing:{at}", persona.not_quite(thing.name, found.products[0].name, hi), options_of(found.products))
        if found.status == "several":
            return question(ask, f"thing:{at}", persona.ask_which(thing.name[:1].upper() + thing.name[1:], hi), options_of(found.products))
        p = found.products[0]
        if not thing.qty:
            if len(ask.things) == 1 and ask.amount:
                thing.qty = ask.amount
            else:
                amounts = [10, 20, 50]
                if op == "order" and p.suggested_reorder_qty > 0:
                    amounts = [p.suggested_reorder_qty, *(n for n in amounts if n != p.suggested_reorder_qty)]
                return question(ask, f"qty:{at}", persona.ask_quantity(p.name, op, hi), [{"name": str(n)} for n in amounts[:3]])
        n, told, stop = _in_pieces(ask, at, p)
        if stop is not None:
            return stop
        if told:
            said_as[p.id] = told
        lines.append((p, n))
    merged: Dict[str, Tuple[ProductFact, int]] = {}
    for p, n in lines:
        merged[p.id] = (p, merged[p.id][1] + n if p.id in merged else n)
    lines = list(merged.values())
    if op == "order":
        return _order_card(ask, facts, lines, said_as)
    return _stock_card(ask, facts, lines, op, said_as)


def _in_pieces(ask: Ask, at: int, p: ProductFact) -> Tuple[int, str, Optional[Reply]]:
    """(how many of [p] the thing at [at] is, "2 box = 20 pcs" when that was worked out, or a question instead)."""
    thing = ask.things[at]
    qty, unit = thing.qty or ask.amount, hearing.plain(thing.unit)
    by_size = units.pieces(qty, unit, p.unit, f"{p.name} {p.size}") if unit else None
    if by_size is not None:
        if by_size != int(by_size):
            return 0, "", question(ask, f"pieces:{at}", say(f"**{p.name}** {p.unit} mein gina jaata hai. Kitne {p.unit}?", f"**{p.name}** is counted in {p.unit}. How many {p.unit}?"))
        return int(by_size), f"{num(qty)} {thing.unit} = {num(by_size)} {p.unit}" if by_size != qty else "", None
    if (stop := _not_whole(ask, qty, p, f"qty:{at}")) is not None:
        return 0, "", stop
    n = int(qty)
    if not unit or units.same_pack(unit, p.unit):
        return n, "", None
    if p.has_pack and units.same_pack(unit, p.pack_unit):
        return n * p.units_per_pack, f"{n} {thing.unit} = {n * p.units_per_pack} {p.unit}", None
    if units.one_is_one(unit, f"{p.name} {p.size}"):
        return n, "", None
    if (size := units.measure(unit)) is not None:
        # Nails that come by the kilo, in a shop that never wrote down more than "pcs".
        return (n, "", None) if size[1] == 1000 else (0, "", question(ask, f"pieces:{at}", say(f"**{p.name}** {p.unit or 'pcs'} mein gina jaata hai. Kitne {p.unit or 'pcs'}?", f"**{p.name}** is counted in {p.unit or 'pcs'}. How many {p.unit or 'pcs'}?")))
    # A tray, a peti, a jodi: nobody has written down how many that is.
    return 0, "", question(ask, f"pack:{at}", say(f"Ek {thing.unit} mein kitne **{p.name}** hote hain?", f"How many **{p.name}** are in one {thing.unit}?"), [{"name": str(k)} for k in (10, 12, 24)])


def _all_of(ask: Ask, facts: InventoryFacts, op: str) -> None:
    """"Saari maggi nikal do" is all of that one, and not of the whole shop."""
    names = names_for(facts)
    place = names.one("place", ask.place)[0] if ask.place else ""
    for thing in ask.things if op == "out" else []:
        found = names.find(thing.name)
        if found.status == "one" and not thing.qty:
            p = found.products[0]
            # None left: one is too many as well, and that is what is said then.
            thing.qty = max(1, min(p.available_qty, p.location_quantities.get(place, 0)) if place else p.available_qty)
    ask.every = ""


def _not_whole(ask: Ask, n: float, p: ProductFact, slot: str) -> Optional[Reply]:
    """Two and a half is asked about, and never made two."""
    return None if n == int(n) else question(ask, slot, say(f"**{p.name}** poore number mein gina jaata hai. Kitne?", f"**{p.name}** is counted in whole numbers. How many?"))


# Where goods come from or go to, and not where they stand.
_ON_THE_WAY = frozenset("gaadi gadi truck tempo lorry auto rickshaw bike cycle van supplier market mandi bazaar bazar delivery customer company factory ghar home".split())


def _place(ask: Ask, facts: InventoryFacts, p: ProductFact, op: str, n: int) -> Tuple[str, Optional[Reply]]:
    """Where the stock moves: the only place, the one that was said, or a question."""
    if ask.place:
        place, choices = names_for(facts).one("place", ask.place)
        if place:
            return place, None
        if choices:
            return "", question(ask, "place", say("Kaunsi jagah?", "Which place?"), [{"name": c} for c in choices[:6]])
        if len(facts.known_locations) > 1 and not set(hearing.words(ask.place)) & _ON_THE_WAY:
            return "", question(ask, "place", say(f"**{ask.place}** naam ki jagah aapki dukaan mein nahi hai. Kaunsi jagah?", f"Your shop has no place called **{ask.place}**. Which place?"), [{"name": k} for k in facts.known_locations[:6]])
        # "Gaadi se utra" says no place at all.
    held = [k for k in p.location_quantities if k]
    if not held:
        # Stock without a place, from an import. It is given one only when there was none of it.
        return (facts.known_locations[0] if p.quantity <= 0 and len(facts.known_locations) == 1 else ""), None
    if len(held) == 1:
        return held[0], None
    options = [{"name": k, "stock": p.location_quantities[k]} for k in held]
    return "", question(ask, "place", say(f"**{p.name}** ek se zyada jagah rakha hai. **{n}** kahan {'add' if op == 'in' else 'kam'} karun?",
                                         f"**{p.name}** is kept in more than one place. Where should I {'add' if op == 'in' else 'take'} the **{n}**{'' if op == 'in' else ' from'}?"), options)


def _its_place(p: ProductFact, place: str) -> str:
    """[place] for [p], or the one place it has when it was never in that one."""
    held = [k for k in p.location_quantities if k]
    return place if place in held or not held and p.quantity <= 0 else held[0] if len(held) == 1 else place if held else ""


def _too_few_there(ask: Ask, p: ProductFact, place: str, there: int, at: int) -> Reply:
    if there <= 0:
        others = [{"name": k, "stock": v} for k, v in p.location_quantities.items() if v > 0 and k != place]
        return question(ask, "place", say(f"**{place}** mein **{p.name}** nahi hai. Kahan se?", f"There is no **{p.name}** in **{place}**. From which place?"), others)
    return question(ask, f"qty:{at}", say(f"**{place}** mein **{p.name}** sirf **{there}** hain. Kitne nikaalun?", f"**{place}** has only **{there}** of **{p.name}**. How many should I take out?"), [{"name": str(there)}])


def _stock_card(ask: Ask, facts: InventoryFacts, lines: List[Tuple[ProductFact, int]], op: str, said_as: Dict[str, str]) -> Reply:
    hi, sign = language.is_hinglish(""), 1 if op == "in" else -1
    for p, n in lines:
        if op == "out" and n > p.available_qty:
            at = next((i for i, t in enumerate(ask.things) if names_for(facts).find(t.name).products[:1] == [p]), 0)
            if p.available_qty <= 0:
                return Reply(say(f"**{p.name}** pehle se khatam hai, isliye kam nahi kar sakti.", f"**{p.name}** is already finished, so there is nothing to take out."), about=[p.id])
            return question(ask, f"qty:{at}", say(f"**{p.name}** sirf **{p.available_qty}** hain. Kitne nikaalun?", f"You have only **{p.available_qty}** of **{p.name}**. How many should I take out?"), [{"name": str(p.available_qty)}])
    reason = ask.words.strip()[:80] or ("Stock came in" if op == "in" else "Stock went out")
    if len(lines) == 1:
        p, n = lines[0]
        place, stop = _place(ask, facts, p, op, n)
        if stop is not None:
            return stop
        if op == "out" and place and (there := p.location_quantities.get(place, 0)) < n:
            return _too_few_there(ask, p, place, there, 0)
        after = p.quantity + sign * n
        fields = [("Stock", f"{num(p.quantity)} → {num(after)} {p.unit}")]
        if place:
            fields.append(("Place", place))
        if p.id in said_as:
            fields.append(("You said", said_as[p.id]))
        card = Card(f"{'Add' if op == 'in' else 'Take out'} {n} {p.name}", {"qty_change": sign * n, "reason": reason, "location": place}, fields)
        reply = _card(ask, "update_stock", card, persona.propose(op, p.name, n, after, "", hi), "Add stock" if op == "in" else "Take out",
                      barcode=p.barcode, product_id=p.id, product_name=p.name,
                      preview={"before": p.quantity, "after": after, "unit": p.unit or "pcs", "entered_as": said_as.get(p.id)})
        reply.about = [p.id]
        return reply
    # Whatever stands in one place needs no asking. For the rest, one answer is enough.
    spread = next(((p, n) for p, n in lines if len([k for k in p.location_quantities if k]) > 1), None)
    place = ""
    if ask.place or spread is not None:
        place, stop = _place(ask, facts, *(spread or lines[0])[:1], op, (spread or lines[0])[1])
        if stop is not None:
            return stop
    where = {p.id: _its_place(p, place) for p, _ in lines}
    for p, n in lines if op == "out" else []:
        if where[p.id] and (there := p.location_quantities.get(where[p.id], 0)) < n:
            at = next((i for i, t in enumerate(ask.things) if names_for(facts).find(t.name).products[:1] == [p]), 0)
            return _too_few_there(ask, p, where[p.id], there, at)
    card = Card(
        f"{'Add stock to' if op == 'in' else 'Take stock from'} {len(lines)} products", {"reason": reason, "location": place}, [("Place", place)] if place else [],
        targets=[{"id": p.id, "barcode": p.barcode, "name": p.name, "stock": p.quantity, "threshold": p.min_threshold, "change": sign * n, "location": where[p.id],
                  # Worth showing only where there is more than one.
                  "place": where[p.id] if len(facts.known_locations) > 1 else "",
                  "before": num(p.quantity), "after": num(p.quantity + sign * n)} for p, n in lines],
        confirm="Add stock" if op == "in" else "Take out",
    )
    said = persona.propose_many(op, [f"**{n} {p.name}**" for p, n in lines[:5]], hi) if len(lines) <= 5 else say(f"**{len(lines)}** cheezein {'add' if op == 'in' else 'kam'}. {persona.go_ahead(True)}", f"{'Adding to' if op == 'in' else 'Taking from'} **{len(lines)}** products. {persona.go_ahead(False)}")
    return _card(ask, MANY, card, said, "Confirm", inner_tool="update_stock", count=len(lines), product_name=f"{len(lines)} products", barcode="", product_id="")


def _supplier_id(facts: InventoryFacts, name: str) -> str:
    return next((v["id"] for v in facts.vendors if name and v["name"] == name), "")


def _order_card(ask: Ask, facts: InventoryFacts, lines: List[Tuple[ProductFact, int]], said_as: Dict[str, str]) -> Reply:
    hi = language.is_hinglish("")
    cost = sum(n * p.cost_price for p, n in lines)
    supplier = names_for(facts).one("supplier", ask.supplier)[0] if ask.supplier else ""
    who = list(dict.fromkeys(supplier or p.vendor_name or "Supplier not set" for p, _ in lines))
    fields = [("Supplier", ", ".join(who[:4]) + (f" and {len(who) - 4} more" if len(who) > 4 else ""))]
    if cost:
        fields.append(("About", rupees(cost)))
    if len(lines) == 1:
        p, n = lines[0]
        if p.lead_time_days:
            fields.append(("Comes in", f"about {p.lead_time_days} days"))
        if p.on_the_way:
            fields.append(("Already on order", num(p.on_the_way)))
        if p.drafted:
            fields.append(("Written, not sent yet", num(p.drafted)))
        if p.id in said_as:
            fields.append(("You said", said_as[p.id]))
        card = Card(f"Order {n} {p.name}", {"reorder_qty": n, "supplier_name": supplier, "supplier_id": _supplier_id(facts, supplier)}, fields)
        reply = _card(ask, "create_purchase_order", card, persona.propose("order", p.name, n, None, rupees(cost) if cost else "", hi), "Make the order",
                      barcode=p.barcode, product_id=p.id, product_name=p.name)
        reply.about = [p.id]
        return reply
    fields.insert(0, ("Orders", "1" if len(who) == 1 else f"{len(who)}, one for each supplier"))
    card = Card(
        f"Order {len(lines)} products", {"supplier_name": supplier, "supplier_id": _supplier_id(facts, supplier)}, fields, confirm="Make the order" if len(who) == 1 else f"Make {len(who)} orders",
        targets=[{"id": p.id, "barcode": p.barcode, "name": p.name, "stock": p.quantity, "threshold": p.min_threshold, "change": n,
                  "before": say(f"{num(p.quantity)} bache", f"{num(p.quantity)} left"), "after": say(f"{num(n)} mangwaiye", f"order {num(n)}")} for p, n in lines],
    )
    said = persona.propose_many("order", [f"**{n} {p.name}**" for p, n in lines], hi) if len(lines) <= 3 else say(
        f"**{len(lines)}** cheezein order karni hain" + (f", kareeb **{rupees(cost)}** ka maal" if cost else "") + f". {persona.go_ahead(True)}",
        f"Ordering **{len(lines)}** products" + (f", about **{rupees(cost)}**" if cost else "") + f". {persona.go_ahead(False)}")
    return _card(ask, MANY, card, said, "Confirm", inner_tool="create_purchase_order", count=len(lines), product_name=f"{len(lines)} products", barcode="", product_id="")


def _group(ask: Ask, facts: InventoryFacts, op: str) -> Reply:
    """The same change to all of a group: "add 5 to all dairy", "order what is low"."""
    scoped, stop = actions.products_of(Ask(category=ask.category, supplier=ask.supplier), facts)
    if stop is not None:
        return question(ask, stop.slot, stop.text, stop.options) if isinstance(stop, Missing) else Reply(getattr(stop, "text", ""))
    whole = not (ask.category or ask.supplier)
    rows = scoped if not whole else list(facts.products)
    if ask.leave_out:
        gone: set = set()
        for said in ask.leave_out:
            name = names_for(facts).one("category", said)[0] or names_for(facts).one("supplier", said)[0]
            found = names_for(facts).find(said)
            gone |= {p.id for p in facts.products if name and (p.is_in({name}) or p.vendor_name == name)} or {p.id for p in found.products if found.status != "maybe"}
        rows = [p for p in rows if p.id not in gone]
    every = ask.every or "all"
    if op == "order" and every == "all" and whole and not ask.amount:
        every = "to_buy"
    if every == "all" and whole:
        return Reply(say("Poori dukaan ke liye ek saath yeh nahi karti. Category ya cheez ka naam boliye.", "I don't do that for the whole shop at once. Tell me a category or the products."))
    rows = [p for p in rows if {"low": p.quantity <= p.min_threshold, "out": p.quantity <= 0, "to_buy": p.needs_reorder}.get(every, True)]
    each = ask.amount or (ask.things[0].qty if ask.things else 0)
    if each != int(each):
        return question(ask, "amount", say("Poora number boliye. Har ek mein kitne?", "In whole numbers, please. How many to each one?"))
    each = int(each)
    if op == "order":
        lines = [(p, each or p.suggested_reorder_qty or max(1, p.min_threshold * 2 - p.available_qty)) for p in rows]
    elif each:
        lines = [(p, each) for p in rows]
    else:
        return question(ask, "amount", say("Har ek mein kitne?", "How many to each one?"), [{"name": str(n)} for n in (5, 10, 20)])
    if op == "out":
        lines = [(p, n) for p, n in lines if p.available_qty >= n]
    lines = [(p, n) for p, n in lines if n > 0]
    if not lines:
        return Reply(say("Aisi koi cheez nahi mili, isliye kuch nahi badla.", "Nothing fits that right now, so I changed nothing."))
    if len(lines) > MOST_PRODUCTS:
        return Reply(say(f"Yeh **{len(lines)}** cheezein hain. Ek baar mein **{MOST_PRODUCTS}** tak karti hoon, category ke hisaab se boliye.", f"That is **{len(lines)}** products. I do up to **{MOST_PRODUCTS}** at once, so go category by category."))
    return _order_card(ask, facts, lines, {}) if op == "order" else _stock_card(ask, facts, lines, op, {})


# ---------------------------------------------------------------------------
# Moving, counting, limits
# ---------------------------------------------------------------------------


def _one_thing(ask: Ask, facts: InventoryFacts) -> Tuple[Optional[ProductFact], Optional[Reply]]:
    hi = language.is_hinglish("")
    if not ask.things:
        return None, question(ask, "things", say("Kaunsi cheez?", "Which product?"), options_of(sorted(facts.products, key=lambda p: -p.units_out_window)[:4]))
    found = names_for(facts).find(ask.things[0].name)
    if found.status == "one":
        return found.products[0], None
    if found.status == "maybe":
        return None, question(ask, "thing:0", persona.not_quite(ask.things[0].name, found.products[0].name, hi), options_of(found.products))
    if found.status == "several":
        return None, question(ask, "thing:0", persona.ask_which(ask.things[0].name, hi), options_of(found.products))
    return None, question(ask, "thing:0", persona.not_found(ask.things[0].name, hi))


def _move(ask: Ask, facts: InventoryFacts) -> Reply:
    p, stop = _one_thing(ask, facts)
    if p is None:
        return stop or Reply("")
    n, told, stop = _in_pieces(ask, 0, p)
    if stop is not None:
        return stop
    names, places = names_for(facts), facts.known_locations
    if len(places) < 2:
        return Reply(say("Aapki dukaan mein ek hi jagah likhi hai.", "Your shop has only one place written down."))
    held = [k for k, v in p.location_quantities.items() if v > 0]
    start = names.one("place", ask.place)[0] if ask.place else held[0] if len(held) == 1 else ""
    end = names.one("place", ask.to_place)[0] if ask.to_place else ""
    if not start:
        return question(ask, "place", say(f"**{p.name}** kahan se uthana hai?", f"Where should I take **{p.name}** from?"), [{"name": k, "stock": v} for k, v in p.location_quantities.items() if v > 0])
    if not end or end == start:
        return question(ask, "to_place", say(f"**{p.name}** kahan rakhna hai?", f"Where should **{p.name}** go?"), [{"name": k} for k in places if k != start][:6])
    if not n:
        return question(ask, "qty:0", say("Kitne?", "How many?"), [{"name": str(p.location_quantities.get(start, 0))}])
    if n > p.location_quantities.get(start, 0):
        return question(ask, "qty:0", say(f"**{start}** mein sirf **{p.location_quantities.get(start, 0)}** hain. Kitne?", f"**{start}** has only **{p.location_quantities.get(start, 0)}**. How many?"))
    card = Card(f"Move {n} {p.name}", {"from_location": start, "to_location": end, "qty": n}, [("From", f"{start} ({p.location_quantities.get(start, 0)})"), ("To", f"{end} ({p.location_quantities.get(end, 0)})"), *([("You said", told)] if told else [])])
    return _card(ask, "transfer_stock", card, say(f"**{n} {p.name}** **{start}** se **{end}** bhej doon?", f"Move **{n} {p.name}** from **{start}** to **{end}**?"), "Move", barcode=p.barcode, product_id=p.id, product_name=p.name)


def _count(ask: Ask, facts: InventoryFacts) -> Reply:
    p, stop = _one_thing(ask, facts)
    if p is None:
        return stop or Reply("")
    said = ask.things[0].qty or ask.amount
    if not said and not re.search(r"\b(?:0|zero|none|khatam|nil)\b", ask.words.lower()):
        return question(ask, "qty:0", say(f"**{p.name}** gin ke kitne nikle?", f"How many **{p.name}** did you count?"))
    n, told, stop = _in_pieces(ask, 0, p) if said else (0, "", None)
    if stop is not None:
        return stop
    place, stop = _place(ask, facts, p, "in", n)
    if stop is not None:
        return question(ask, "place", say("Kahan gina?", "Which place did you count?"), stop.options)
    # The books may know nothing of it there. Its stock elsewhere stays as it is.
    now = p.location_quantities.get(place, 0) if place and p.location_quantities else p.quantity
    fields = [("Stock", f"{num(now)} → {num(n)} {p.unit}"), *([("Place", place)] if place else []), *([("You said", told)] if told else [])]
    if place and p.quantity != now:
        fields.append(("In all then", f"{num(p.quantity - now + n)} {p.unit}"))
    card = Card(f"Correct count of {p.name}", {"actual_stock": n, "notes": "Counted", "location": place}, fields)
    return _card(ask, "audit_inventory", card, say(f"**{p.name}** ki ginti **{num(now)}** se **{num(n)}** kar doon?", f"Change the count of **{p.name}** from **{num(now)}** to **{num(n)}**?"), "Save count", barcode=p.barcode, product_id=p.id, product_name=p.name, preview={"before": now, "after": n, "unit": p.unit or "pcs"})


def _limit(ask: Ask, facts: InventoryFacts) -> Reply:
    p, stop = _one_thing(ask, facts)
    if p is None:
        return stop or Reply("")
    if ask.amount:
        ask.things[0].qty, ask.amount = ask.amount, 0.0
    n, told, stop = _in_pieces(ask, 0, p) if ask.things[0].qty else (0, "", None)
    if stop is not None:
        return stop
    if not n:
        return question(ask, "amount", say(f"**{p.name}** kitne bachne par bataun?", f"At how many **{p.name}** left should I tell you?"), [{"name": str(p.reorder_point)}] if p.reorder_point else [])
    card = Card(f"Low stock limit of {p.name}", {"new_threshold": n}, [("Limit", f"{p.min_threshold} → {n}"), *([("You said", told)] if told else [])])
    return _card(ask, "set_reorder_threshold", card, say(f"**{p.name}** **{n}** bachne par bata doon?", f"Tell you when only **{n}** of **{p.name}** are left?"), "Save", barcode=p.barcode, product_id=p.id, product_name=p.name)


# ---------------------------------------------------------------------------
# A new product
# ---------------------------------------------------------------------------


def _new_product(ask: Ask, facts: InventoryFacts) -> Reply:
    thing = ask.things[0] if ask.things else Thing("")
    name = (ask.name or thing.name).strip()
    name = " ".join(w[:1].upper() + w[1:] for w in name.split())
    if not name:
        return question(ask, "name", say("Is cheez ka naam kya hai?", "What is it called?"))
    # A shop that has it already wants more of it, not a second one.
    same = names_for(facts).find(name)
    if same.status == "one" and "different" not in ask.words and _is_same(name, same.products[0]):
        p, other = same.products[0], {"name": say("Nahi, alag cheez hai", "No, it is different")}
        if thing.qty:
            return question(ask, "same", say(f"**{p.name}** aapki list mein pehle se hai, **{p.quantity}** hain. Isi mein **{num(thing.qty)}** jodun?", f"**{p.name}** is already in your list, with **{p.quantity}** left. Shall I add **{num(thing.qty)}** to it?"),
                            [{"name": say("Haan, isi mein jodo", "Yes, add to it")}, other])
        return question(ask, "same", say(f"**{p.name}** aapki list mein pehle se hai, **{p.quantity}** hain. Isme kitne jodun?", f"**{p.name}** is already in your list, with **{p.quantity}** left. How many should I add to it?"),
                        [{"name": "10"}, {"name": "20"}, {"name": "50"}, other])
    if thing.qty != int(thing.qty):
        return question(ask, "qty:0", say(f"**{name}** poore number mein gina jaata hai. Kitne hain?", f"**{name}** is counted in whole numbers. How many do you have?"))
    skipped = ask.words.lower()
    if not ask.amount and "no price" not in skipped:
        return question(ask, "amount", say(f"**{name}** kitne mein bechte hain?", f"What price do you sell **{name}** at?"), [{"name": say("Baad mein", "Later")}])
    if not thing.qty and "none now" not in skipped:
        return question(ask, "qty:0", say(f"**{name}** kitne hain?", f"How many **{name}** do you have?"), [{"name": "0"}, {"name": "10"}, {"name": "20"}])
    places = facts.known_locations
    place = names_for(facts).one("place", ask.place)[0] if ask.place else ""
    if not place and len(places) > 1 and thing.qty:
        return question(ask, "place", say(f"**{name}** kahan rakha hai?", f"Where do you keep **{name}**?"), [{"name": k} for k in places[:6]])
    # Stock in no place at all is lost at the next change, as the app adds up the places.
    place = place or (places[0] if places else writes.USUAL_PLACE)
    category = names_for(facts).one("category", ask.category)[0] if ask.category else ""
    n = int(thing.qty)
    args = {"name": name, "quantity": n, "location": place, "selling_price": ask.amount, "category_name": category,
            "category_id": (facts.category_by_name(category) or {}).get("id", ""), "unit": thing.unit}
    fields = [("Price", rupees(ask.amount) if ask.amount else say("Baad mein", "Not set")), ("How many", f"{num(n)} {thing.unit}".strip()), *([("Place", place)] if place else []), *([("Category", category)] if category else [])]
    return _card(ask, "create_product", Card(f"Add {name}", args, fields), say(f"**{name}** list mein jod doon?", f"Add **{name}** to your list?"), "Add product", barcode="", product_id="", product_name=name)


_SIZE = re.compile(r"(\d+(?:\.\d+)?)\s*(kg|g|gm|gms|gram|grams|ml|l|ltr|litre|liter|mg)\b")


def _is_same(name: str, p: ProductFact) -> bool:
    """Whether [name] is [p], and not another size or kind of it."""
    ours, theirs = _SIZE.search(hearing.plain(name)), _SIZE.search(hearing.plain(f"{p.name} {p.size}"))
    if ours and theirs and (float(ours[1]), ours[2][0]) != (float(theirs[1]), theirs[2][0]):
        return False
    said, known = set(hearing.words(name)), hearing.words(p.name)
    return sum(1 for w in known if any(hearing.alike(w, s) >= 0.85 for s in said)) >= 0.6 * len(known)


# ---------------------------------------------------------------------------
# The answer to a question
# ---------------------------------------------------------------------------

_LATER = re.compile(r"\b(?:later|baad|skip|chhodo|chodo|pata nahi|don t know|nahi pata|abhi nahi)\b")


def picked(pending: Dict[str, Any], line: str) -> Optional[Dict[str, Any]]:
    """The option [line] names, or counts to: "the second one"."""
    said, options = hearing.plain(line), pending.get("options") or []
    # "Ek hazaar", to "how much did they pay?", is a number and not the first answer.
    a_number = str(pending.get("slot") or "").partition(":")[0] in {"qty", "amount", "pack", "pieces", "quantity", "phone"}
    for option in options:
        if said and said in {hearing.plain(str(option.get("name") or "")), hearing.plain(str(option.get("barcode") or ""))}:
            return option
    if not options or a_number or len(said.split()) > 4 or _WAIT.search(said):
        return None
    at = _ordinal(said)
    return options[at] if at is not None and -len(options) <= at < len(options) else None


_AROUND_A_NUMBER = frozenset("kaadu kadu illa illai alla nako make it change that to no nahi nahin actually instead only just karo kar do kardo bas ko sirf please ji hai pieces piece pcs packet packets rs rupees rupaye".split())


def edited(pending: Dict[str, Any], line: str) -> Optional[Ask]:
    """The card's request with another number, when a number is all that was said."""
    ask = ask_from(pending.get("form") or {})
    said = hearing.words(line)
    numbers = spoken_numbers(line)
    if len(numbers) != 1 or len(said) > 6 or [w for w in said if w not in _AROUND_A_NUMBER and not _is_number(w)]:
        return None
    n = numbers.pop()
    if ask.do in {"payment", "expense", "price", "credit", "limit"}:
        ask.amount = n
    elif len(ask.things) == 1:
        ask.things[0].qty = n
        # "Nahi 25 piece", after two boxes, is no 25 boxes.
        ask.things[0].unit = _unit_in(said) or ask.things[0].unit
        if ask.do in STOCK:
            ask.amount = 0
    elif ask.do in STOCK and ask.every:
        ask.amount = n
    else:
        return None
    return ask


def _unit_in(words: Sequence[str]) -> str:
    """What a number was counted in: the "box" of "2 box"."""
    return next((w for w in words if units.known(w) and not _is_number(w)), "")


def _is_number(word: str) -> bool:
    return bool(spoken_numbers(word)) or word.replace(".", "", 1).isdigit()


def answered(pending: Dict[str, Any], line: str, facts: InventoryFacts) -> Optional[Ask]:
    """The request with its open question answered by [line], when that is plain to see.

    A tapped answer, a bare number or a bare name. Anything longer goes to the
    reader, which is shown the question.
    """
    ask, slot = ask_from(pending.get("form") or {}), str(pending.get("slot") or "")
    plain = hearing.plain(line)
    options = pending.get("options") or []
    choice = picked(pending, line)
    said = str(choice["name"]) if choice else line.strip()
    if slot == "do":
        words_said = set(hearing.plain(said).split())
        way = "count" if choice is not None and words_said & {"hi", "there"} else next((do for do, words in _WAYS.items() if words_said & words), "")
        ask.do = way or ask.do
        return ask if way else None
    if slot == "same":
        numbers = spoken_numbers(said)
        if len(numbers) == 1 and len(plain.split()) <= 4:
            return Ask(do="stock_in", things=[Thing(ask.name or (ask.things[0].name if ask.things else ""), numbers.pop())], place=ask.place)
        if choice is None and not re.search(r"\b(?:add|jod\w*|haan|yes|isi|isme|usi|different|alag|nahi|no|new|nayi|naya)\b", plain):
            return None
        if re.search(r"\b(?:different|alag|nahi|no|new|nayi|naya)\b", hearing.plain(said)):
            ask.words = f"{ask.words} different".strip()
            return ask
        thing = ask.things[0] if ask.things else Thing(ask.name)
        return Ask(do="stock_in", things=[Thing(ask.name or thing.name, thing.qty, thing.unit)], place=ask.place)
    kind, _, at = slot.partition(":")
    if ask.do == "expense" and choice is None and kind in {"amount", "words"} and len(numbers := spoken_numbers(line)) == 1 and len(plain.split()) <= 6:
        # "Chai pani 90", to either question, answers both.
        what = " ".join(w for w in line.split() if hearing.plain(w) not in _AROUND_A_NUMBER | {"ka", "ke", "ki", "mein", "for", "on", "ko", "diye", "lage", "kharch", "hue"} and not _is_number(hearing.plain(w)))
        ask.amount, ask.words = numbers.pop(), what or ask.words
        return ask
    if kind in {"qty", "amount", "pack", "quantity", "pieces"}:
        if _LATER.search(plain) and ask.do == "new_product":
            ask.words = f"{ask.words} {'no price' if kind == 'amount' else 'none now'}".strip()
            return ask
        numbers = spoken_numbers(said) or {float(w) for w in hearing.words(said) if w.replace(".", "", 1).isdigit()}
        words = [w for w in hearing.words(said) if not units.known(w) and w not in {"rs", "rupees", "rupaye", "rupay", "packet", "packets", "pcs", "piece", "pieces", "only", "bas", "hai", "hain", "kar", "do", "karo", "units"}]
        if len(numbers) != 1 or len(words) > 3:
            return None
        n = numbers.pop()
        if kind == "amount":
            ask.amount = n
        elif kind == "quantity":
            ask.things = ask.things or [Thing("")]
            ask.things[0].qty = n
        else:
            thing = ask.things[int(at or 0)] if ask.things else Thing(ask.name)
            if not ask.things:
                ask.things = [thing]
            if kind == "pack":
                thing.qty, thing.unit = thing.qty * n, ""
            elif kind == "pieces":
                thing.qty, thing.unit = n, ""
            else:
                thing.qty, thing.unit = n, _unit_in(hearing.words(said)) or thing.unit
                if n == 0 and ask.do in {"new_product", "count"}:
                    ask.words = f"{ask.words} {'none now' if ask.do == 'new_product' else 'zero'}".strip()
        return ask
    names = names_for(facts)
    if kind == "things" and choice is None and ask.do in STOCK and len(numbers := spoken_numbers(line)) == 1:
        # "Vim bar 6", to "what should I take out?"
        rest = " ".join(w for w in hearing.words(line) if w not in _AROUND_A_NUMBER and not _is_number(w))
        found = names.find(rest)
        if found.status == "one":
            ask.things, ask.amount = [Thing(found.products[0].name, numbers.pop())], 0
            return ask
    if kind in {"thing", "things"}:
        if choice is None and (len(plain.split()) > 5 or any(w.isdigit() for w in plain.split())):
            return None
        choices = [o.get("name") for o in options]
        found = names.find(said)
        rows = [p for p in found.products if not choices or p.name in choices or kind == "things"] or (found.products if found.status == "one" else [])
        tapped = facts.lookup(str(choice.get("barcode") or "")) if choice else None
        if tapped is not None:
            rows = [tapped]                      # two can have the same name, never the same code
        if len(rows) != 1:
            return None
        ref = rows[0].name if names.find(rows[0].name).status == "one" else rows[0].barcode or rows[0].id
        if kind == "thing":
            ask.things[int(at or 0)].name = ref
        else:
            ask.things = [Thing(ref, ask.amount if ask.do in STOCK else 0.0)]
        return ask
    if kind in {"party", "supplier", "category", "place", "to_place"}:
        name, _ = names.one({"party": "customer", "to_place": "place"}.get(kind, kind), said)
        if not name or choice is None and len(plain.split()) > 5:
            return None
        setattr(ask, kind, name)
        return ask
    if kind == "phone":
        digits = re.sub(r"\D", "", line)
        if len(digits) < 10:
            return None
        ask.phone = digits[-10:]
        return ask
    if kind in {"name", "words"} and 0 < len(plain.split()) <= 7 and "?" not in line:
        setattr(ask, kind, said.strip(" ."))
        return ask
    return None


_NOT_THAT = frozenset("no not nahi nahin nai na naa arre are sorry galat wrong wala wali wale ka ki ke hai it is the one i mean matlab".split())


def renamed(pending: Dict[str, Any], line: str, facts: InventoryFacts) -> Optional[Ask]:
    """The card's request for another product: "nahi, parle g"."""
    ask, said = ask_from(pending.get("form") or {}), hearing.words(line)
    rest = [w for w in said if w not in _NOT_THAT]
    if len(ask.things) != 1 or not rest or rest == said or len(said) > 7 or any(_is_number(w) for w in rest):
        return None
    found = names_for(facts).find(" ".join(rest))
    if not names_for(facts).covers(" ".join(rest), found.products):
        return None
    ask.things[0].name = found.products[0].name if found.status == "one" else " ".join(rest)
    return ask


def corrected(ask: Ask, waiting: Ask, line: str) -> Ask:
    """"No, parle g" after "add 20 maggi": the twenty still stands."""
    if (ask.do == waiting.do and ask.do in STOCK and len(ask.things) == len(waiting.things) == 1 and not ask.things[0].qty
            and set(hearing.words(line)) & {"no", "not", "nahi", "nahin", "nai", "na", "arre", "sorry", "galat", "wrong", "wala", "wali"}):
        ask.things[0].qty, ask.things[0].unit = waiting.things[0].qty, ask.things[0].unit or waiting.things[0].unit
    return ask


_WAYS = {
    "stock_in": {"add", "jodo", "jod", "daalo", "daal", "in", "badhao", "aaye", "aaya", "aa"},
    "stock_out": {"take", "out", "nikalo", "nikaalo", "nikal", "nikaal", "kam", "ghatao", "hatao", "remove", "bika", "bike", "bik", "sold"},
    "order": {"order", "mangwao", "mangwa", "mangao", "manga"},
}


def which_way(ask: Ask, line: str, facts: InventoryFacts, before: Sequence[Ask]) -> Optional[Reply]:
    """"Vim bar 6" does not say what to do with them. What was being done just now, or a question."""
    number = bool(ask.things and ask.things[0].qty) or bool(ask.amount)
    if len(ask.things) != 1 or ask.every or not (ask.do in STOCK or number and ask.do in {"price", "count", "limit", "look"}):
        return None
    if set(hearing.words(line)) & {"rs", "rupee", "rupees", "rupaye", "rupay", "rate", "price"}:
        return None
    found = names_for(facts).find(ask.things[0].name)
    known = [w for p in found.products for w in hearing.words(f"{p.name} {p.brand} {p.unit} {p.pack_unit}")]
    if any(w not in known and any(w in verbs for verbs in _WAYS.values()) for w in hearing.words(line)):
        return None                              # "mangwa" is no mango: it says what to do
    if not known or any(not _is_number(w) and w not in _AROUND_A_NUMBER and not any(hearing.alike(w, k) >= 0.75 or len(w) > 2 and k.startswith(w) for k in known) for w in hearing.words(line)):
        return None                              # some word is about more than the name and the number
    earlier = next((a.do for a in before if a.do in STOCK), "")
    if earlier:
        ask.do = earlier
        return None
    n, name = ask.things[0].qty or ask.amount, found.products[0].name if found.status == "one" else ask.things[0].name
    ask = Ask(do="stock_in", things=[Thing(name, n, ask.things[0].unit)])
    return question(ask, "do", say(f"**{num(n) + ' ' if n else ''}{name}** ka kya karun?", f"What should I do with **{num(n) + ' ' if n else ''}{name}**?"),
                    [{"name": name} for do, name in (("stock_in", say("Add karo", "Add")), ("stock_out", say("Nikaalo", "Take out")), ("order", say("Order karo", "Order")),
                                                     ("count", say(f"{num(n)} hi hain", f"There are {num(n)}") if n else "")) if name and who.may(NEEDS[do])])


# "Ek minute", "pehle wala nahi".
_WAIT = re.compile(r"\b(?:ek|one|1|do|2) (?:minute|min|second|sec|mint)\b|\b(?:nahi|nahin|nai|not|no|ruko|ruk|wait|mat)\b")
_ORDINALS = ({"first", "1st", "pehla", "pehle", "pehli"}, {"second", "2nd", "doosra", "dusra", "doosri", "dusri"},
             {"third", "3rd", "teesra", "tisra", "teesri", "tisri"}, {"fourth", "4th", "chautha", "chauthi"})


def _ordinal(plain: str) -> Optional[int]:
    said = set(plain.split())
    if said & {"last", "aakhri", "akhri"}:
        return -1
    return next((i for i, words in enumerate(_ORDINALS) if said & words), None)


def on_screen(pending: Optional[Dict[str, Any]]) -> str:
    """What is waiting for an answer, in words, for the reader."""
    if not pending:
        return ""
    form = json.dumps(pending.get("form") or {}, ensure_ascii=False)
    if pending.get("tool") == QUESTION:
        shown = "; ".join(str(o.get("name")) for o in pending.get("options") or [])
        return f"a question, {json.dumps(re.sub(r'[*]', '', str(pending.get('question') or '')), ensure_ascii=False)}{f' with these to tap: {shown}' if shown else ''}. It is about {form}"
    return f"a card waiting for yes or no, for {form}"


# ---------------------------------------------------------------------------
# Doing it
# ---------------------------------------------------------------------------


def run(action: Dict[str, Any], facts: InventoryFacts, company_id: str, permissions: Any) -> Tuple[str, Dict[str, Any]]:
    """Do what a card said, against the shop as it is now. (what to say, a record of it).

    The permission is looked at here and not only when the card was made: this is
    the one place every change passes through.
    """
    tool = str(action.get("tool") or "")
    real = str(action.get("inner_tool") or "") if tool == MANY else tool
    needed = _needed(real, args := dict(action.get("args") or {}), action)
    if needed is None:
        return say("Yeh main yahan se nahi kar sakti.", "I can't do that from here."), {"tool": tool, "result": {"success": False, "error": "unknown action"}}
    if not allowed(needed, permissions):
        return say("Aapko iski ijazat nahi hai, isliye kuch nahi badla.", "You are not allowed to do this, so nothing was changed."), {"tool": tool, "result": {"success": False, "error": "permission_denied"}}
    if tool == MANY:
        return _run_many(action, real, args, facts, company_id)
    hi = language.is_hinglish("")
    if tool == "create_product":
        result = writes.create_product(company_id=company_id, **args)
        if not result.get("success"):
            return _failed(result), {"tool": tool, "result": result}
        return say(f"Ho gaya! **{result['product_name']}** list mein aa gaya, **{result['quantity']}** hain.", f"Done! **{result['product_name']}** is in your list, with **{result['quantity']}**."), {"tool": tool, "result": result}
    product = facts.by_id(str(action.get("product_id") or "")) or facts.lookup(str(action.get("barcode") or ""))
    if product is None:
        return say(f"**{action.get('product_name')}** ab list mein nahi hai, isliye kuch nahi badla.", f"**{action.get('product_name')}** is not in your list any more, so nothing was changed."), {"tool": tool, "result": {"success": False, "error": "product not found"}}
    result = _run_one(tool, product, args, company_id)
    if not result.get("success"):
        return _failed(result), {"tool": tool, "result": result}
    if tool == "update_stock":
        n = int(result["qty_change"])
        text = persona.done("in" if n > 0 else "out", product.name, abs(n), result["new_stock"], hi)
    elif tool == "create_purchase_order":
        text = persona.done("order", product.name, result["reorder_qty"], None, hi)
    elif tool == "transfer_stock":
        text = say(f"Ho gaya! **{result['qty']} {product.name}** ab **{result['to_location']}** mein hain.", f"Done. **{result['qty']} {product.name}** are now in **{result['to_location']}**.")
    elif tool == "audit_inventory":
        spot = str(args.get("location") or "") if len([v for v in product.location_quantities.values() if v]) > 1 or args.get("location") not in product.location_quantities else ""
        text = say(f"Likh liya! **{product.name}** {f'**{spot}** mein ' if spot else ''}ab **{result['actual_stock']}** hai.", f"Saved. **{product.name}** is now **{result['actual_stock']}**{f' in **{spot}**' if spot else ''}.")
    else:
        text = say(f"Theek hai! **{product.name}** **{result['new_threshold']}** bachte hi bata doongi.", f"Okay. I will tell you when **{result['new_threshold']}** of **{product.name}** are left.")
    return text, {"tool": tool, "result": result}


def needs(ask: Ask) -> List[str]:
    """Everything that has to be allowed for a change."""
    if ask.do not in IN_APP:
        return [NEEDS[ask.do]]
    action = actions.BY_NAME[IN_APP[ask.do]]
    return [p for p in (action.permission, action.also) if p]


def _needed(tool: str, args: Dict[str, Any], action: Dict[str, Any]) -> Optional[str]:
    """What a card needs that the server carries out. None for one it does not know."""
    if tool == "update_stock":
        n = args.get("qty_change") or next((row.get("change") for row in action.get("targets") or [] if row.get("change")), 0)
        return NEEDS["stock_in" if int(n) > 0 else "stock_out"]
    return next((NEEDS[do] for do, name in _TOOL.items() if name == tool), None)


def _failed(result: Dict[str, Any]) -> str:
    if result.get("unsure"):
        return say("Mujhe pakka nahi pata ki yeh likha gaya ya nahi. Pehle ek baar dekh lijiye.", "I can't tell whether that was saved. Please look before you ask for it again.")
    why = str(result.get("error") or "something went wrong").rstrip(".")
    return say(f"Yeh nahi ho paya: {why}. Kuch nahi badla.", f"I could not do that: {why}. Nothing was changed.")


def _run_one(tool: str, product: ProductFact, args: Dict[str, Any], company_id: str) -> Dict[str, Any]:
    if tool == "update_stock":
        return writes.update_stock(product, int(args["qty_change"]), str(args.get("reason") or "Nova"), company_id, location=args.get("location") or None)
    if tool == "create_purchase_order":
        n = int(args["reorder_qty"])
        done = writes.create_orders([(product, n)], company_id, str(args.get("supplier_name") or ""), str(args.get("supplier_id") or ""))[0]
        return {**done, "product_name": product.name, "barcode": product.barcode, "reorder_qty": n}
    if tool == "transfer_stock":
        return writes.transfer_stock(product, args["from_location"], args["to_location"], int(args["qty"]), company_id)
    if tool == "audit_inventory":
        return writes.audit_inventory(product, int(args["actual_stock"]), str(args.get("notes") or "Counted"), company_id, location=args.get("location") or None)
    return writes.set_min_threshold(product, int(args["new_threshold"]), company_id)


def _run_many(action: Dict[str, Any], tool: str, args: Dict[str, Any], facts: InventoryFacts, company_id: str) -> Tuple[str, Dict[str, Any]]:
    """Every line of a card. One that is refused does not stop the others, and is named.

    When the database does not answer, nothing more is tried: that one has to be looked at
    first, and going on would only make a longer list of maybes.
    """
    lines, failed, places = [], [], {}
    for row in action.get("targets") or []:
        product = facts.by_id(str(row.get("id") or "")) or facts.lookup(str(row.get("barcode") or ""))
        if product is None:
            failed.append((str(row.get("name")), "not in the list any more"))
        elif int(row.get("change") or 0):
            lines.append((product, int(row["change"])))
            places[product.id] = str(row.get("location") or args.get("location") or "") or None
    done: List[str] = []
    unsure: List[str] = []
    if tool == "create_purchase_order":
        made = writes.create_orders(lines, company_id, str(args.get("supplier_name") or ""), str(args.get("supplier_id") or ""))
        for order in made:
            names = [ln["name"] for ln in order["lines"]]
            if order["success"]:
                done += names
            elif order.get("unsure"):
                unsure += names
            else:
                failed += [(n, str(order.get("error"))) for n in names]
        good = sum(1 for o in made if o["success"])
        head = say(f"Ho gaya! **{len(done)}** cheezon ka order ban gaya" + (f", **{good}** supplier ke liye alag alag." if good > 1 else ".") + " Supplier ko **Purchase Orders** se bhej dijiye.",
                   f"Done! The order for **{len(done)}** products is written" + (f", as **{good}** orders, one for each supplier." if good > 1 else ".") + " Send it from **Purchase Orders**.")
    else:
        for product, change in lines:
            result = writes.update_stock(product, change, str(args.get("reason") or "Nova"), company_id, location=places[product.id])
            if result.get("success"):
                done.append(product.name)
            elif result.get("unsure"):
                unsure.append(product.name)
                break
            else:
                failed.append((product.name, str(result.get("error"))))
        head = say(f"Ho gaya! {some(done)} ka stock badal diya.", f"Done! I changed the stock of {some(done)}.")
    if not done:
        head = "" if unsure else say("Kuch nahi badla.", "Nothing was changed.")
    if unsure:
        known = {*done, *unsure, *(n for n, _ in failed)}
        untouched = [p.name for p, _ in lines if p.name not in known]
        head = (head + "\n\n" + say(f"{joined(unsure)} ka pakka nahi pata ki likha gaya ya nahi. Pehle use dekh lijiye.", f"I can't tell whether {joined(unsure)} was saved. Please look at it first.")).strip()
        if untouched:
            head += " " + say(f"{some(untouched)} ko abhi nahi badla.", f"I have not changed {some(untouched)} yet.")
    if failed:
        head += "\n\n" + "\n".join(f"- **{n}**: {why}" for n, why in failed[:10])
    return head, {"tool": "bulk_" + tool, "result": {"success": bool(done), "applied": len(done), "failed": len(failed), "skipped": 0, "products": done, "errors": [{"name": n, "error": w} for n, w in failed]}}
