"""Questions that want an opinion: should I, what if, why.

"Should I order 100?", "what if I sell it at 15?" and "why did sales go down?" follow
from the shop's own figures, so the verdict is worked out here and no model is asked.
It was tried: of a powder nobody had bought in four months the model said not to give a
discount.

For everything else the figures are worked out first and handed over with the
question, and the model turns them into a few plain sentences. Each sentence is looked
at before anybody sees it: one with a number that was not handed over, or that claims
to have done something, is left out.
"""

from __future__ import annotations

import re
from collections import Counter
from typing import Any, AsyncIterator, List, Optional, Tuple

import facts as fact_layer
import hearing
import honest
import language
import model
import persona
import sums
import who
from answers import NOT_FOR_YOU, SIDE_BY_SIDE, Answer, days_text, item_rows, num, product_card, rupees, say, side_by_side, some, table, when_text
from asks import Ask
from facts import InventoryFacts, ProductFact
from names import names_for
from spoken_numbers import spoken_numbers

MOST_PRODUCTS = 4

_SYSTEM = f"""{persona.VOICE}
They want your opinion. Give it from the FIGURES of their shop, which were just worked out:
- First what to do, or yes or no. Then why, with the one or two figures that decide it. Two to four short sentences. No headings, lists or tables.
- Use only numbers that stand in FIGURES or in their question, written the same way. Never work out a number yourself, not even an easy one.
- If FIGURES do not say it, say that you cannot tell, and what they would have to write down in the app for you to know.
- You have not done anything and cannot from here. Never say that something was ordered, added, changed or sent. You may offer to.
- Nothing about other shops, the market or the news: you do not see them. Never what a medicine is for, or how much of it to take: a doctor says that.
- Only the answer: no praise, no chatter around it, no question back."""


# ---------------------------------------------------------------------------
# The figures
# ---------------------------------------------------------------------------


def _about(p: ProductFact, facts: InventoryFacts) -> List[str]:
    lines = [f"{p.name}: {num(p.quantity)} {p.unit or 'pieces'} left" + (f", sells for {rupees(p.selling_price)}" if p.selling_price else ", no selling price written down")
             + (f", bought for {rupees(p.cost_price)}" if p.cost_price else ", no buying price written down" if who.may(*who.COSTS) else "")
             + (f", so {rupees(p.unit_margin)} ({p.margin_pct:.1f}%) earned on one." if p.margin_pct is not None else ".")]
    if p.sells:
        lines.append(f"It sells about {_speed(p)}, so what is left lasts about {days_text(p.days_of_supply)}." if p.quantity > 0 else f"It is finished. It used to sell about {_speed(p)}.")
        lines.append(f"The app's advice: buy {num(p.suggested_reorder_qty)} now." if p.needs_reorder else "The app's advice: no need to buy it now.")
    elif facts.history_is_reliable:
        since = p.days_since_last_sale
        lines.append(f"It was last sold {since} days ago." if since is not None else "No sale of it is written down in the last 4 months.")
    else:
        lines.append("Hardly any sales are written down in this shop yet, so how fast it sells is not known.")
    if p.on_the_way:
        lines.append(f"{num(p.on_the_way)} more are already on order.")
    if p.vendor_name:
        lines.append(f"It comes from {p.vendor_name}" + (f" and takes about {days_text(p.lead_time_days)} to come." if p.lead_time_days else "."))
    soon = next((b for b in [*facts.expired(), *facts.expiring(90)] if b.product_id == p.id), None)
    if soon is not None and soon.expiry_date is not None:
        left = soon.days_until_expiry() or 0
        lines.append(f"{num(soon.quantity)} of them {'expired' if left < 0 else 'expire'} on {fact_layer.local_day(soon.expiry_date):%d %b %Y}.")
    if who.may(*who.BILLS):
        sold = sums.sales(facts, sums.days_for("last_days", 30), sums.Only(frozenset({p.id}))).total
        lines.append(f"Sold in the last 30 days: {num(sold.units)}, for {rupees(sold.paid)}.")
    return lines


def _speed(p: ProductFact) -> str:
    d = p.daily_burn_rate
    return f"{num(round(d))} a day" if d >= 1 else f"{num(round(d * 7))} a week" if d * 7 >= 1 else f"{num(max(1, round(d * 30)))} a month"


def _speed_said(p: ProductFact) -> str:
    d = p.daily_burn_rate
    if d >= 1:
        return say(f"roz kareeb {num(round(d))}", f"about {num(round(d))} a day")
    if d * 7 >= 1:
        return say(f"hafte mein kareeb {num(round(d * 7))}", f"about {num(round(d * 7))} a week")
    return say(f"mahine mein kareeb {num(max(1, round(d * 30)))}", f"about {num(max(1, round(d * 30)))} a month")


_WHY = re.compile(r"\b(?:why|kyun|kyon|kyu|kyo|kyoon)\b")


_EARN = re.compile(r"\b(?:kamai|profit|munafa|nafa|fayda|faida|earn\w*|margin)\b")


def asks_why(line: str) -> bool:
    return bool(_WHY.search(hearing.plain(line)))


def _why_sales(ask: Ask, facts: InventoryFacts, earned: bool) -> Optional[Answer]:
    """What changed between these days and the ones before: bills, products, empty shelves, customers."""
    if ask.when == "today":
        now, was = (s.total for s in sums.held(facts, [sums.days_for(w) for w in ("today", "yesterday")]))
        a, b = (now.profit, was.profit) if earned else (now.paid, was.paid)
        return Answer(say(f"Din abhi baaki hai: ab tak **{rupees(a)}**. Kal poore din mein **{rupees(b)}** thi.", f"The day is not over: **{rupees(a)}** so far. Yesterday it was **{rupees(b)}** for the whole day."), "prose", used=Counter(bills=now.bills + was.bills))
    days = sums.days_for(ask.when or "last_days", ask.days or (30 if earned else 7))
    if days.one or days.name in {"last_week", "last_month"} or sums.before(days) is None:
        # "Since last week" and "than last month" are about now, held against then.
        days = sums.days_for("last_days", 30 if "month" in days.name else 7)
    before = sums.before(days)
    if before is None:
        return None
    now, was = sums.held(facts, [days, before], per="product")
    if not was.total.paid:
        return Answer(say("Usse pehle ki bikri likhi nahi hai, isliye compare nahi kar sakti.", "No sales are written down for the days before, so I can't compare."), "prose")
    a, b = (now.total.profit, was.total.profit) if earned else (now.total.paid, was.total.paid)
    noun, when = say("Kamai" if earned else "Bikri", "Profit" if earned else "Sales"), when_text(days)
    if a >= b:
        text = say(f"{noun} kam nahi hui: {when} **{rupees(a)}**, usse pehle **{rupees(b)}**.", f"{noun} did not go down: **{rupees(a)}** {when}, and **{rupees(b)}** before that.")
        return Answer(text, "prose", used=Counter(bills=now.total.bills + was.total.bills))
    text = say(f"{noun} **{rupees(b - a)}** kam hui: {when} **{rupees(a)}**, usse pehle **{rupees(b)}**.", f"{noun} went down by **{rupees(b - a)}**: **{rupees(a)}** {when}, **{rupees(b)}** before that.")
    amount = lambda r: r.profit if earned else r.paid  # noqa: E731
    newer = {r.key: amount(r) for r in now.rows}
    fell = sorted(((amount(r) - newer.get(r.key, 0.0), r) for r in was.rows if amount(r) > newer.get(r.key, 0.0)), key=lambda x: -x[0])[:5]
    reasons = []
    if was.total.bills > now.total.bills:
        reasons.append(say(f"Bill kam bane: **{now.total.bills}**, pehle **{was.total.bills}**.", f"Fewer bills: **{now.total.bills}**, against **{was.total.bills}**."))
    if fell:
        reasons.append(say(f"Sabse zyada {some([r.name for _, r in fell[:2]])} kam {'bika' if len(fell) == 1 else 'bike'}.", f"{some([r.name for _, r in fell[:2]])} fell most."))
    empty = [p for _, r in fell if (p := facts.by_id(r.key)) and p.quantity <= 0]
    if empty:
        reasons.append(say(f"{some([p.name for p in empty])} khatam {'hai' if len(empty) == 1 else 'hain'}, isliye bik nahi {'sakta' if len(empty) == 1 else 'sakte'}.", f"{some([p.name for p in empty])} {'is' if len(empty) == 1 else 'are'} finished, so there is none to sell."))
    came = {r.key for r in sums.sales(facts, days, per="customer").rows}
    away = [r for r in sums.sales(facts, before, per="customer").rows if r.key and r.key not in came and r.paid > 0][:2]
    if away:
        reasons.append(say(f"{some([r.name for r in away], people=True)} is baar nahi aaye.", f"{some([r.name for r in away])} did not come this time."))
    return Answer(
        " ".join([text, *reasons[:3]]) + table([say("Cheez", "Product"), say("Pehle", "Before"), say("Ab", "Now"), say("Kam", "Less by")], [[f"**{r.name}**", rupees(amount(r)), rupees(newer.get(r.key, 0.0)), rupees(by)] for by, r in fell]),
        used=Counter(bills=now.total.bills + was.total.bills), about=[p.id for p in empty[:1]],
        actions=[{"label": f"Order {num(empty[0].suggested_reorder_qty)} {empty[0].name}"[:40], "prompt": f"order {empty[0].suggested_reorder_qty} {empty[0].name}", "icon": "order"}] if empty and empty[0].suggested_reorder_qty else [],
    )


def _why_unsold(p: ProductFact, facts: InventoryFacts) -> Answer:
    """Nobody can tell why a thing does not sell. What is known of it, and what can be tried."""
    since = p.days_since_last_sale
    text = say(f"Wajah to nahi bata sakti. **{p.name}** {f'**{since}** din se' if since is not None else '4 mahine mein ek bhi'} nahi bika", f"I can't tell the reason. **{p.name}** {f'has not sold in **{since}** days' if since is not None else 'has not sold at all in 4 months'}")
    if p.quantity > 0 and p.cost_price > 0:
        text += say(f", aur **{rupees(p.cost_value)}** phansa hai.", f", and **{rupees(p.cost_value)}** is stuck in it.")
    else:
        text += "."
    if p.quantity > 0 and p.unit_margin > 0 and p.cost_price > 0:
        text += say(f" Rate thoda kam karke dekhiye: ek par **{rupees(p.unit_margin)}** tak ki jagah hai. Ya use saamne rakhiye.", f" Try a lower price: there is room for up to **{rupees(p.unit_margin)}** on each. Or put it where people see it.")
    return Answer(text, "prose", visual=product_card(p), items=item_rows([p]), used=Counter(products=1), about=[p.id], actions=[{"label": "Change price", "prompt": f"change price of {p.name}", "icon": "price"}])


def settled(ask: Ask, line: str, facts: InventoryFacts) -> Optional[Answer]:
    """The advice that needs no opinion: a number they think of buying, a price they think of
    asking, and why sales went down. None when it is anything else."""
    why = asks_why(line)
    names = names_for(facts)
    if why and not ask.things and ask.about in {"sales", "earned", "bills", "grow", "overview", ""}:
        earned = ask.about == "earned" or bool(_EARN.search(hearing.plain(line)))
        if missing := who.missing("earned" if earned else "sales"):
            return Answer(say(*NOT_FOR_YOU[missing]), "prose")
        return _why_sales(ask, facts, earned) if facts.bills_loaded else None
    if not why and 2 <= len(ask.things) <= SIDE_BY_SIDE and not ask.amount and not any(t.qty for t in ask.things):
        # "Maggi or Lays, which is better?" The one that earns more.
        each = [names.find(t.name) for t in ask.things]
        if all(f.status == "one" for f in each) and len({f.products[0].id for f in each}) == len(each):
            return side_by_side([f.products[0] for f in each])
    if len(ask.things) != 1:
        return None
    found = names.find(ask.things[0].name)
    if found.status != "one":
        return None
    p, n = found.products[0], int(ask.things[0].qty)
    if why and not p.sells:
        return _why_unsold(p, facts)
    if why or ask.about not in {"to_buy", "price"} and not (n or ask.amount):
        return None
    if ask.about != "price" and (n or ask.about == "to_buy" or not ask.amount):
        text = _on_buying(p, n or (0 if ask.percent else int(ask.amount)), facts)
    else:
        price = _price_meant(ask, p)
        if not price:
            return None
        if missing := who.missing("cost"):
            return Answer(say(*NOT_FOR_YOU[missing]), "prose")
        text = _on_price(p, price)
    offer, buttons = _buttons(ask, p)
    return Answer(text, "prose", visual=product_card(p), items=item_rows([p]), about=[p.id], used=Counter(products=1), offer=offer, actions=buttons)


def _on_buying(p: ProductFact, n: int, facts: InventoryFacts) -> str:
    name, want = f"**{p.name}**", p.suggested_reorder_qty
    if not p.sells:
        if not facts.history_is_reliable or p.quantity <= 0:
            return say(f"Pakka nahi bata sakti: {name} ki bikri likhi nahi hai. Thode hi lijiye.", f"I can't say for sure: no sales of {name} are written down. Buy only a few.")
        return say(f"Nahi. {name} bik nahi raha, aur **{num(p.quantity)}** pade hain.", f"No. {name} is not selling, and **{num(p.quantity)}** are left.")
    have = p.available_qty + p.on_the_way
    lasts_now = days_text(have / p.daily_burn_rate) if have > 0 else ""
    left = say(f"**{num(have)}** hain, kareeb **{lasts_now}** ke liye", f"you have **{num(have)}**, enough for about **{lasts_now}**") if have > 0 else say("abhi khatam hai", "it is finished now")
    speed = say(f"{_speed_said(p)} bikta hai", f"it sells {_speed_said(p)}")
    if not n:
        if p.needs_reorder:
            return say(f"Haan, **{num(want)} {p.name}** mangwa lijiye: {left}, aur {speed}.", f"Yes, order **{num(want)} {p.name}**: {left}, and {speed}.")
        return say(f"Abhi zaroorat nahi: {left}, aur {speed}.", f"No need yet: {left}, and {speed}.")
    after = days_text((have + n) / p.daily_burn_rate)
    cost = say(f" Kharcha **{rupees(n * p.cost_price)}**.", f" It costs **{rupees(n * p.cost_price)}**.") if p.cost_price else ""
    if (have + n) / p.daily_burn_rate > 90 and n > want * 1.5:
        better = say(f" **{num(want)}** kaafi hain.", f" **{num(want)}** is enough.") if p.needs_reorder else say(" Abhi mangwane ki zaroorat nahi.", " There is no need to order now.")
        return say(f"Nahi, **{num(n)}** bahut zyada hain: {left}. **{num(n)}** aur lene par **{after}** chalega.", f"No, **{num(n)}** is too many: {left}. With **{num(n)}** more it lasts **{after}**.") + better
    if p.needs_reorder:
        few = say(f" **{num(want)}** lena behtar rahega.", f" **{num(want)}** would be better.") if n < want * 0.6 else ""
        return say(f"Haan, mangwa lijiye: {left}. **{num(n)}** aane par **{after}** chalega.", f"Yes, order them: {left}. With **{num(n)}** more it lasts **{after}**.") + few + cost
    return say(f"Abhi zaroorat nahi: {left}. **{num(n)}** aur lene par **{after}** chalega.", f"No need yet: {left}. With **{num(n)}** more it lasts **{after}**.") + cost


def _price_meant(ask: Ask, p: ProductFact) -> float:
    if not ask.amount or p.selling_price <= 0 and (ask.percent or ask.way in {"up", "down"}):
        return 0.0
    step = p.selling_price * ask.amount / 100 if ask.percent else ask.amount
    if ask.percent or ask.way in {"up", "down"}:
        # "20% discount" and "10% kam" come down; only a rise is said to be one.
        return round(max(0.0, p.selling_price + step if ask.way == "up" else p.selling_price - step), 2)
    return ask.amount


def _on_price(p: ProductFact, price: float) -> str:
    name, was = f"**{p.name}**", p.selling_price
    if p.cost_price <= 0:
        return say(f"Kamai nahi bata sakti: {name} ka kharid rate likha nahi hai.", f"I can't tell the profit: no buying price is written down for {name}.")
    earn, now = round(price - p.cost_price, 2), p.unit_margin
    if earn <= 0:
        stuck = say(" Sirf tab, jab ruka hua maal nikalna ho.", " Only do it to get rid of stock that does not sell.") if not p.sells and p.quantity > 0 else ""
        return say(f"Nahi, **{rupees(price)}** mein har {name} par **{rupees(-earn)}** ka nuksaan hai: aata hi **{rupees(p.cost_price)}** mein hai.", f"No, at **{rupees(price)}** you lose **{rupees(-earn)}** on each {name}: it costs you **{rupees(p.cost_price)}**.") + stuck
    by = abs(round(earn - now, 2))
    each = say(f"**{rupees(price)}** mein ek par **{rupees(earn)}** bachega", f"at **{rupees(price)}** you earn **{rupees(earn)}** on each")
    each += (say(f", abhi se **{rupees(by)}** {'zyada' if earn > now else 'kam'}", f", **{rupees(by)}** {'more' if earn > now else 'less'} than now") if by >= 0.01 and was > 0 else "")
    if price < was:
        if not p.sells and p.quantity > 0:
            return say(f"Haan, try kijiye: {name} abhi bik nahi raha, aur **{rupees(p.cost_value)}** phansa hai. Phir bhi {each}.", f"Yes, try it: {name} is not selling now, and **{rupees(p.cost_value)}** is stuck in it. Even so, {each}.")
        more = f"{num(round((now / earn - 1) * 100))}%"
        if p.days_of_supply > 90:
            return say(f"Try kar sakte hain: {name} dheere bikta hai, **{num(p.quantity)}** maal **{days_text(p.days_of_supply)}** chalega. {each[:1].upper() + each[1:]}. Utni hi kamai ke liye **{more}** zyada bechne padenge.", f"You can try it: {name} sells slowly, and the **{num(p.quantity)}** you have last **{days_text(p.days_of_supply)}**. {each[:1].upper() + each[1:]}. To earn the same you must sell **{more}** more.")
        return say(f"Zaroorat nahi lagti: {name} {_speed_said(p)} bikta hai. {each[:1].upper() + each[1:]}. Utni hi kamai ke liye **{more}** zyada bechne padenge.", f"There seems no need: {name} sells {_speed_said(p)}. {each[:1].upper() + each[1:]}. To earn the same you must sell **{more}** more.")
    if price > was > 0:
        return each[:1].upper() + each[1:] + say(". Log phir bhi lenge ya nahi, yeh pehle se nahi bata sakti: thoda badhaiye aur dekhiye.", ". Whether people still buy it I can't say beforehand: raise it a little, and watch.")
    return each[:1].upper() + each[1:] + "."


def _shop(facts: InventoryFacts, a_week: bool = False) -> List[str]:
    lines = [f"The shop has {len(facts.products)} products in {len(facts.category_names)} categories, worth {rupees(sums.worth(facts.products)['selling'])} at selling price."]
    sees_profit = who.may(*who.PROFIT)
    if who.may(*who.BILLS) and facts.bills_loaded:
        # Whatever they compare, a week or a month, both are here.
        for n in (7, 30) if not a_week else (30, 7):
            days = sums.days_for("last_days", n)
            before = sums.before(days)
            now, was = sums.held(facts, [days, before], per="product") if before else (sums.sales(facts, days, per="product"), None)
            earned = f" {f'profit {rupees(now.total.profit)}' if now.total.units else 'profit not known'}{' at most, because some goods have no buying price' if now.total.at_most else ''}," if sees_profit else ""
            lines.append(f"Last {n} days: sales {rupees(now.total.paid)},{earned} {now.total.bills} bills."
                         + (f" The {n} days before: sales {rupees(was.total.paid)},{f' profit {rupees(was.total.profit)},' if sees_profit else ''} {was.total.bills} bills." if was and was.total.paid else f" Nothing is written down for the {n} days before."))
        top = sorted(now.rows, key=lambda r: -r.paid)[:5]
        if top:
            lines.append(f"Sold most in these last {n} days: " + "; ".join(f"{r.name} {rupees(r.paid)} ({num(r.units)} pieces{f', {rupees(r.profit)} earned' if sees_profit else ''})" for r in top) + ".")
        if was and was.total.paid:
            old = {r.key: r.paid for r in was.rows}
            moved = sorted(((r.paid - old.get(r.key, 0), r.name) for r in now.rows), key=lambda m: m[0])
            moved += [(-paid, facts.by_id(key).name) for key, paid in old.items() if key not in {r.key for r in now.rows} and facts.by_id(key)]  # type: ignore[union-attr]
            fell, rose = [m for m in sorted(moved) if m[0] < 0][:3], [m for m in sorted(moved, reverse=True) if m[0] > 0][:3]
            if fell:
                lines.append("Sold less than before: " + "; ".join(f"{name} {rupees(-by)} less" for by, name in fell) + ".")
            if rose:
                lines.append("Sold more than before: " + "; ".join(f"{name} {rupees(by)} more" for by, name in rose) + ".")
        due = sums.owed_to_shop(facts)
        if due:
            lines.append(f"Customers owe {rupees(sum(d.amount for d in due))}, {rupees(sum(d.late for d in due))} of it late. Most: {due[0].party} {rupees(due[0].amount)}.")
    if facts.history_is_reliable:
        stuck = facts.not_selling()
        if stuck:
            held = sum(p.cost_value for p in stuck)
            lines.append(f"Not sold in {fact_layer.NOT_SELLING_DAYS} days: " + "; ".join(p.name + (f" ({rupees(p.cost_value)} in it)" if held else "") for p in stuck[:4]) + "." + (f" {rupees(held)} is stuck in {len(stuck)} products." if held else ""))
    buy = facts.needs_reorder
    lines.append("To buy now: " + "; ".join(f"{num(p.suggested_reorder_qty)} {p.name}" for p in buy[:4]) + (f"; {len(buy)} products in all." if len(buy) > 4 else ".") if buy else "Nothing has to be bought now.")
    if facts.at_a_loss:
        p = facts.at_a_loss[0]
        lines.append(f"Sold below cost: {p.name}, costs {rupees(p.cost_price)}, sells for {rupees(p.selling_price)}.")
    best = sorted((p for p in facts.products if p.margin_pct is not None), key=lambda p: -(p.margin_pct or 0))[:3]
    if best:
        lines.append("Best profit on one: " + "; ".join(f"{p.name} {p.margin_pct:.1f}%" for p in best) + ".")
    return lines


def _part(ask: Ask, facts: InventoryFacts) -> List[str]:
    """The same for one supplier's or one category's goods."""
    names, rows = names_for(facts), list(facts.products)
    said = []
    for kind, name, fits in (("supplier", ask.supplier, lambda p, names: p.vendor_name in names), ("category", ask.category, lambda p, names: p.is_in(names))):
        known = names.groups(kind, name)[0] if name else []
        if known:
            rows = [p for p in rows if fits(p, known)]
            said += known
    if not said:
        return _shop(facts)
    lines = [f"{' and '.join(said)}: {len(rows)} products, worth {rupees(sums.worth(rows)['selling'])} at selling price."]
    buy = [p for p in facts.needs_reorder if p in rows]
    lines.append("To buy now from these: " + "; ".join(f"{num(p.suggested_reorder_qty)} {p.name}" for p in buy) + "." if buy else "Nothing of these has to be bought now.")
    stuck = [p for p in facts.not_selling() if p in rows] if facts.history_is_reliable else []
    if stuck:
        lines.append(f"Not sold in {fact_layer.NOT_SELLING_DAYS} days: " + "; ".join(p.name for p in stuck[:5]) + ".")
    if who.may(*who.BILLS) and rows:
        sold = sums.sales(facts, sums.days_for("last_days", 30), sums.of_products(rows), per="product")
        lines.append(f"Sold in the last 30 days: {rupees(sold.total.paid)}{f', {rupees(sold.total.profit)} earned' if who.may(*who.PROFIT) else ''}.")
        units = {r.key: r.units for r in sold.rows}
        rows.sort(key=lambda p: -units.get(p.id, 0))
        lines += [f"{p.name}: {num(units.get(p.id, 0))} sold in 30 days, {num(p.quantity)} left" + (f", {rupees(p.unit_margin)} earned on one." if p.margin_pct is not None else ".") for p in rows[:8]]
    return lines


# ---------------------------------------------------------------------------
# The words
# ---------------------------------------------------------------------------

async def advise(ask: Ask, line: str, facts: InventoryFacts) -> AsyncIterator[Any]:
    """Sentences as they are ready, then the Answer they make up."""
    ready = settled(ask, line, facts)
    if ready is not None:
        yield ready
        return
    names = names_for(facts)
    products: List[ProductFact] = []
    for thing in ask.things:
        found = names.find(thing.name)
        products += [p for p in found.products if p not in products and found.status != "maybe"]
    products = products[:MOST_PRODUCTS]
    figures = [ln for p in products for ln in _about(p, facts)]
    if not products:
        figures = _part(ask, facts) if ask.supplier or ask.category else _shop(facts, ask.when in {"this_week", "last_week", "today", "yesterday"} or 0 < ask.days <= 14)
    if who.missing("cost"):
        figures.append("They may not see buying prices and profit in this shop. If they ask about those, say so.")
    offer, buttons = _buttons(ask, products[0]) if len(products) == 1 else (None, [])
    known = honest.numbers(" ".join(figures)) | honest.numbers(line) | {float(n) for n in spoken_numbers(line)}
    said: List[str] = []
    try:
        words = model.stream(
            "advice", _SYSTEM + persona.answer_in(language.is_hinglish("")),
            [{"text": "FIGURES:\n" + "\n".join(figures) + f"\n\nTHEIR QUESTION: {line[:400]}"}], max_tokens=350, timeout=15,
        )
        async for sentence in honest.sentences(words, known):
            yield f" {sentence}" if said else sentence
            said.append(sentence)
    except model.ModelError:
        pass
    by = "llm"
    if not said:
        # What was worked out says it too, only drier.
        text, by = _dry(products), "deterministic"
        if not text:
            raise model.ModelError("unavailable", "nothing to say")
        said = [text]
        yield text
    one = products[0] if len(products) == 1 else None
    yield Answer(" ".join(said), "prose", visual=product_card(one) if one else None, items=item_rows(products) or None, offer=offer, actions=buttons,
                 about=[p.id for p in products], steps=[("Worked out the figures", f"{len(figures)} of them", "compute")] if by == "llm" else [])


def _dry(products: List[ProductFact]) -> str:
    if not products:
        return ""
    p = products[0]
    if p.needs_reorder:
        return say(f"**{p.name}** ke **{num(p.available_qty)}** bache hain. **{num(p.suggested_reorder_qty)}** mangwa lijiye.", f"**{num(p.available_qty)}** of **{p.name}** are left. Buy **{num(p.suggested_reorder_qty)}**.")
    return say(f"**{p.name}** ke **{num(p.available_qty)}** hain, abhi mangwane ki zaroorat nahi.", f"You have **{num(p.available_qty)}** of **{p.name}**, so there is no need to buy now.")


def _buttons(ask: Ask, p: ProductFact) -> Tuple[Optional[Ask], List[Any]]:
    """What can be done about it, to tap. The words make no offer by themselves."""
    price = _price_meant(ask, p) if ask.amount and not any(t.qty for t in ask.things) and ask.about != "to_buy" else 0
    if price > p.cost_price > 0:
        plain = f"{price:g}"
        return None, [{"label": say(f"Rate {plain} karo", f"Set price to {plain}"), "prompt": f"change price of {p.name} to {plain}", "icon": "price"}]
    if p.needs_reorder and p.suggested_reorder_qty > 0:
        return None, [{"label": f"Order {num(p.suggested_reorder_qty)}", "prompt": f"order {p.suggested_reorder_qty} {p.name}", "icon": "order"}]
    return None, []
