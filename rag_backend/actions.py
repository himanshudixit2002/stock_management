"""Things the *app* does after a yes: payments, expenses, prices, customers.

Each one takes what was asked, asks for whatever is missing, refuses what cannot
work, and otherwise describes exactly what will happen. It never does it. The app
does, when the person taps the card, through the same code its own screens use.

That split is the point. Recording a payment has to refuse credit notes, refuse
overpayment and keep a part-paid late bill late. The app already does all of
that; a second copy here would be the one that got it wrong.

To add one: a class here, listed in ``ACTIONS``, its name in ``asks.IN_APP`` and
the prompt, and its counterpart in ``lib/screens/ai/actions/nova_actions.dart``.
``actions.json`` ties the two together, and a test on each side fails if they
drift apart.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional, Tuple, Union

import expenses
import hearing
import language
import persona
import sums
import units
import who
from answers import num, say
from asks import Ask as Form
from facts import InventoryFacts, ProductFact
from money import rupees
from names import names_for

MAX_TARGETS = 100
MAX_OPTIONS = 6
_METHOD_LABEL = {"cash": "Cash", "upi": "UPI", "card": "Card", "bank": "Bank transfer", "cheque": "Cheque"}


@dataclass
class Missing:
    """One thing is missing, or what was given cannot be right. The text says why."""

    slot: str
    text: str
    # {name, note}: tapping one answers the question.
    options: List[Dict[str, Any]] = field(default_factory=list)


@dataclass
class Refuse:
    text: str


@dataclass
class Card:
    """What will happen, in full."""

    title: str
    args: Dict[str, Any]
    fields: List[Tuple[str, str]] = field(default_factory=list)
    # Many of the same change: {name, before, after}.
    targets: List[Dict[str, Any]] = field(default_factory=list)
    warning: str = ""
    # The button, where the usual wording does not fit.
    confirm: str = ""


Outcome = Union[Missing, Refuse, Card]


# ---------------------------------------------------------------------------
# Finding who and what
# ---------------------------------------------------------------------------


def _party(form: Form, facts: InventoryFacts, kind: str = "customer") -> Tuple[str, Optional[Outcome]]:
    """(the name in the shop's books, or a question about it)."""
    if not form.party:
        return "", None
    name, choices = names_for(facts).one(kind, form.party)
    if name:
        return name, None
    if choices:
        return "", Missing("party", say(f"Kaunsa **{form.party}**?", f"Which **{form.party}**?"), [{"name": c} for c in choices[:MAX_OPTIONS]])
    said = form.party[:1].upper() + form.party[1:]
    return "", Missing("party", say(f"**{said}** naam ka koi {kind} nahi mila. Kaun tha?", f"I can't find a {kind} called **{said}**. Who was it?"), _owing(facts) if kind == "customer" else [])


def _owing(facts: InventoryFacts) -> List[Dict[str, Any]]:
    return [{"name": d.party, "note": f"owes {rupees(d.amount)}"} for d in sums.owed_to_shop(facts)[:MAX_OPTIONS] if d.party_id]


def _customer_id(facts: InventoryFacts, name: str) -> str:
    return next((c["id"] for c in facts.customers if c["name"].lower() == name.lower()), "")


def _called(facts: InventoryFacts, name: str) -> str:
    """The name as the customer knows it. "Ramesh (0001)" is only for the shop, to tell two apart."""
    return next((c.get("called") or name for c in facts.customers if c["name"] == name), name)


def products_of(form: Form, facts: InventoryFacts) -> Tuple[List[ProductFact], Optional[Outcome]]:
    """The products a request names, by name or as a whole category or supplier."""
    names = names_for(facts)
    found: List[ProductFact] = []
    for thing in form.things:
        hit = names.find(thing.name)
        if hit.status == "one":
            found.append(hit.products[0])
        elif hit.status == "maybe":
            return [], Missing(f"thing:{form.things.index(thing)}", persona.not_quite(thing.name, hit.products[0].name, language.is_hinglish("")), options_of(hit.products))
        elif hit.status == "several":
            return [], Missing(f"thing:{form.things.index(thing)}", say(f"**{thing.name}** mein se kaunsa?", f"Which **{thing.name}**?"), options_of(hit.products))
        else:
            return [], Missing(f"thing:{form.things.index(thing)}", say(f"**{thing.name}** aapki list mein nahi mila. Uska aur kya naam hai?", f"I can't find **{thing.name}** in your list. What else could it be called?"))
    if not found and (form.category or form.supplier):
        rows = list(facts.products)
        for kind, said, fits in (("category", form.category, lambda p, names: p.is_in(names)), ("supplier", form.supplier, lambda p, names: p.vendor_name in names)):
            if said:
                chosen, choices = names.groups(kind, said)
                if not chosen:
                    return [], Missing(kind, say(f"Kaunsi {kind}?" if kind == "category" else f"Kaunsa {kind}?", f"Which {kind}?"), [{"name": c} for c in (choices or (facts.category_names if kind == "category" else facts.supplier_names))[:MAX_OPTIONS]])
                rows = [p for p in rows if fits(p, chosen)]
        found = rows
    return found, None


def options_of(products: List[ProductFact]) -> List[Dict[str, Any]]:
    return [{"name": p.name, "barcode": p.barcode or p.id, "stock": p.quantity} for p in products[:MAX_OPTIONS]]


def whole_number(qty: float, p: ProductFact) -> Tuple[int, Optional[Missing]]:
    """The app counts in whole pieces. Two and a half is asked about, and never made two."""
    if qty != int(qty):
        return 0, Missing("quantity", say(f"**{p.name}** poore number mein gina jaata hai. Kitne?", f"**{p.name}** is counted in whole numbers. How many?"))
    return int(qty), None


def packs_of(p: ProductFact, unit: str) -> int:
    """How many pieces one [unit] of [p] is, as far as the shop has written it down."""
    return p.units_per_pack if p.has_pack and units.same_pack(unit, p.pack_unit) and not units.same_pack(unit, p.unit) else 1


# ---------------------------------------------------------------------------
# The actions
# ---------------------------------------------------------------------------


class Action:
    name = ""
    # "You are not allowed to ..." uses this.
    does = ""
    permission = ""
    # The app's feature, when a shop can have it switched off.
    feature = ""
    confirm = "Confirm"
    example = ""

    # Has to be allowed as well: it is on the card, or in the question that comes before it.
    also = ""

    def settle(self, form: Form, facts: InventoryFacts, sees_bills: bool = True) -> Outcome:
        raise NotImplementedError


class RecordPayment(Action):
    name = "record_payment"
    does = "record payments"
    permission = "canRecordPayments"
    also = "canViewInvoices"
    feature = "paymentsLedger"
    confirm = "Record payment"
    example = "Sharma paid 5000 by UPI"

    def settle(self, form: Form, facts: InventoryFacts, sees_bills: bool = True) -> Outcome:
        name, problem = _party(form, facts)
        if problem is not None:
            return problem
        if not name:
            owing = _owing(facts)
            return Missing("party", say("Kisne paise diye?", "Who paid?"), owing) if owing else Refuse(say("Abhi kisi se kuch lena baaki nahi hai, isliye payment kis bill par likhun?", "Nobody owes you anything right now, so there is no bill to put a payment on."))
        due = next(iter(sums.owed_to_shop(facts, name)), None)
        if due is None:
            return Refuse(say(f"**{name}** se abhi kuch lena baaki nahi hai, isliye yeh kisi bill par nahi likh sakti.", f"**{name}** owes nothing right now, so there is no bill to put this on."))
        everything = [{"name": rupees(due.amount), "note": "all of it"}]
        full = re.search(r"\b(?:all|full|fully|everything|pura|poora|sab|clear\w*|settle\w*|chukta)\b", form.words.lower())
        amount = round(form.amount or (due.amount if full else 0), 2)
        if not amount:
            return Missing("amount", say(f"**{name}** ne kitne diye? Lena **{rupees(due.amount)}** hai.", f"How much did **{name}** pay? They owe **{rupees(due.amount)}**."), everything)
        if amount > due.amount + 0.01:
            return Missing("amount", say(f"**{name}** se **{rupees(due.amount)}** hi lena hai, isliye **{rupees(amount)}** nahi likh sakti. Kitne diye?", f"**{name}** owes **{rupees(due.amount)}**, so I can't record **{rupees(amount)}**. How much was it?"), everything)
        left, split = amount, []
        # The oldest bill is paid first.
        for bill in sorted(due.bills, key=lambda b: (b.due is None, b.due or b.at)):
            part = round(min(left, bill.owing), 2)
            if part <= 0:
                break
            split.append({"invoice_id": bill.id, "invoice_number": bill.number or bill.id, "amount": part})
            left = round(left - part, 2)
        after, method = round(due.amount - amount, 2), form.method or "cash"
        goes = ", ".join(s["invoice_number"] + (f" ({rupees(s['amount'])})" if len(split) > 1 else "") for s in split)
        return Card(
            f"Record {rupees(amount)} from {name}",
            {"customer": name, "amount": amount, "method": method, "allocations": split, "owed_after": after},
            [("Paid by", _METHOD_LABEL[method]), ("Goes to", goes), ("Still to pay", rupees(after) if after > 0 else "Nothing")],
        )


class AddExpense(Action):
    name = "add_expense"
    does = "add expenses"
    permission = "canManageExpenses"
    feature = "expenses"
    confirm = "Add expense"
    example = "add expense 500 for tea"

    def settle(self, form: Form, facts: InventoryFacts, sees_bills: bool = True) -> Outcome:
        label = form.words.strip() or form.name.strip()
        label = label[:1].upper() + label[1:60]
        if not form.amount:
            return Missing("amount", say(f"{label} ka kitna kharcha hua?" if label else "Kitna kharcha hua?", f"How much was it for {label.lower()}?" if label else "How much was it?"))
        if not label:
            return Missing("words", say(f"**{rupees(form.amount)}** kis cheez ke the?", f"What was the **{rupees(form.amount)}** for?"), [{"name": n} for n in ("Rent", "Electricity", "Salary", "Transport", "Tea and snacks")])
        head = expenses.kind_of(label)
        fields = [("For", label), ("Kind", expenses.TITLE.get(head, "Other"))]
        if form.method:
            fields.append(("Paid by", _METHOD_LABEL[form.method]))
        return Card(
            f"Add expense {rupees(form.amount)}",
            {"amount": round(form.amount, 2), "category": head, "label": label, "method": form.method, "paid": True}, fields,
        )


class _AddParty(Action):
    noun = ""

    def existing(self, facts: InventoryFacts) -> List[str]:
        raise NotImplementedError

    def settle(self, form: Form, facts: InventoryFacts, sees_bills: bool = True) -> Outcome:
        name = (form.name or form.party or form.supplier).strip()
        name = name.title() if name.islower() else name
        if not name:
            return Missing("name", say(f"{self.noun.capitalize()} ka naam?", f"What is the {self.noun}'s name?"))
        if name.lower() in {n.lower() for n in self.existing(facts)}:
            return Refuse(say(f"**{name}** naam ka {self.noun} pehle se hai.", f"You already have a {self.noun} called **{name}**."))
        phone = re.sub(r"\D", "", form.phone)[-10:]
        if len(phone) != 10:
            return Missing("phone", say(f"**{name}** ka phone number?", f"What is **{name}**'s phone number?"))
        return Card(f"Add {self.noun} {name}", {"name": name, "phone": phone}, [("Name", name), ("Phone", phone)])


class AddCustomer(_AddParty):
    name = "add_customer"
    does = "add customers"
    permission = "canAddCustomers"
    feature = "customers"
    confirm = "Add customer"
    example = "add customer Ravi 98765 43210"
    noun = "customer"

    def existing(self, facts: InventoryFacts) -> List[str]:
        return facts.customer_names


class AddSupplier(_AddParty):
    name = "add_supplier"
    does = "add suppliers"
    permission = "canAddVendors"
    feature = "suppliers"
    confirm = "Add supplier"
    example = "add supplier Metro Wholesale 98200 11111"
    noun = "supplier"

    def existing(self, facts: InventoryFacts) -> List[str]:
        return facts.supplier_names


class AddCategory(Action):
    name = "add_category"
    does = "add categories"
    permission = "canManageCategories"
    feature = "categories"
    confirm = "Add category"
    example = "add a category called Frozen"

    def settle(self, form: Form, facts: InventoryFacts, sees_bills: bool = True) -> Outcome:
        name = (form.name or form.category).strip()
        name = name.title() if name.islower() else name
        if not name:
            return Missing("name", say("Category ka naam kya rakhein?", "What should the category be called?"))
        if name.lower() in {c.lower() for c in facts.category_names}:
            return Refuse(say(f"**{name}** category pehle se hai.", f"You already have a category called **{name}**."))
        return Card(f"Add category {name}", {"name": name}, [("Name", name)])


class ChangePrice(Action):
    name = "change_price"
    does = "change prices"
    permission = "canEditProducts"
    confirm = "Change price"
    example = "increase Dairy prices by 5%"

    def settle(self, form: Form, facts: InventoryFacts, sees_bills: bool = True) -> Outcome:
        if form.buying and not who.may(*who.COSTS):
            return Refuse(say("Kharid rate wahi badalte hain jo unhe dekh sakte hain. Owner se poochhiye.", "Only whoever sees the buying prices can change them. Ask the owner."))
        rows, problem = products_of(form, facts)
        if problem is not None:
            return problem
        if not rows:
            return Missing("things", say("Kis cheez ka rate badalna hai?", "Which product's price should I change?"))
        if len(rows) > MAX_TARGETS:
            return Refuse(say(f"Yeh {len(rows)} cheezein hain. Ek baar mein {MAX_TARGETS} tak ke rate badalti hoon, isliye chhota group boliye.", f"That is {len(rows)} products. I change up to {MAX_TARGETS} prices at a time, so pick a smaller group."))
        label = "Buying price" if form.buying else "Selling price"
        now = [(p, p.cost_price if form.buying else p.selling_price) for p in rows]
        one, way, amount = rows[0], form.way or "to", form.amount
        if form.percent and way == "to":
            way = "up"
        if not amount:
            if len(rows) == 1:
                verb = {"up": "go up by", "down": "come down by"}.get(form.way, "be")
                karna = {"up": "Kitna badhana hai?", "down": "Kitna kam karna hai?"}.get(form.way, "Kitna rakhna hai?")
                return Missing("amount", say(f"**{one.name}** ka rate abhi **{rupees(now[0][1])}** hai. {karna}", f"**{one.name}** is at **{rupees(now[0][1])}**. What should it {verb}?"))
            return Missing("amount", say(f"In {len(rows)} cheezon ka rate kitna badalna hai? Rupaye ya percent boliye.", f"By how much should I change those {len(rows)} prices? An amount or a percent."))
        changes = []
        for p, before in now:
            if form.percent:
                after = before * (1 + amount / 100 if way == "up" else 1 - amount / 100)
            else:
                after = {"up": before + amount, "down": before - amount}.get(way, amount)
            after = round(after, 2)
            if (before > 0 or way == "to") and after != before:
                changes.append((p, before, after))
        if not changes:
            return Refuse(say(f"**{one.name}** ka rate pehle se **{rupees(now[0][1])}** hai.", f"**{one.name}** is already at **{rupees(now[0][1])}**.") if len(rows) == 1 else say("Inme se koi rate nahi badlega.", "None of those prices would change."))
        if any(after <= 0 for _, _, after in changes):
            return Missing("amount", say("Isse rate zero ya usse bhi kam ho jayega. Kitna rakhna hai?", "That would take a price to zero or below. What should it be?"))
        losing = [
            p for p, _, after in changes
            if (other := p.selling_price if form.buying else p.cost_price) > 0 and (after >= other if form.buying else after <= other)
        ]
        warning = "" if not losing else f"{losing[0].name} would then sell at a loss." if len(losing) == 1 else f"{len(losing)} of these would then sell at a loss."
        args = {
            "field": "costPrice" if form.buying else "sellingPrice",
            "changes": [{"product_id": p.id, "name": p.name, "from": b, "to": a} for p, b, a in changes],
        }
        if len(changes) == 1:
            p, before, after = changes[0]
            fields = [(label, f"{rupees(before)} → {rupees(after)}")]
            sell, buy = (p.selling_price, after) if form.buying else (after, p.cost_price)
            if sell > 0 and buy > 0:
                fields.append(("You earn on one", f"{rupees(sell - buy)} ({(sell - buy) / sell * 100:.1f}%)") if sell >= buy else ("You lose on one", rupees(buy - sell)))
            return Card(f"Change {'buying ' if form.buying else ''}price of {p.name}", args, fields, warning=warning)
        by = f"{amount:g}%" if form.percent else rupees(amount)
        return Card(
            f"Change {len(changes)} {'buying' if form.buying else 'selling'} prices", args,
            [("Change", f"{'+' if way == 'up' else '-' if way == 'down' else 'to '}{by}")],
            targets=[{"name": p.name, "before": rupees(b), "after": rupees(a)} for p, b, a in changes],
            warning=warning, confirm=f"Change {len(changes)} prices",
        )


class SetCredit(Action):
    name = "set_credit"
    does = "manage customer credit"
    permission = "canManageCreditLimits"
    feature = "creditControl"
    confirm = "Save"
    example = "set credit limit of Sharma to 20000"

    def settle(self, form: Form, facts: InventoryFacts, sees_bills: bool = True) -> Outcome:
        name, problem = _party(form, facts)
        if problem is not None:
            return problem
        if not name:
            return Missing("party", say("Kaunsa customer?", "Which customer?"), _owing(facts) if sees_bills else [])
        customer_id = _customer_id(facts, name)
        if not customer_id:
            return Refuse(say(f"**{name}** bills par hai, par customer list mein nahi. Pehle use jod dijiye.", f"**{name}** is on your bills but not saved as a customer. Add them first."))
        owed = sum(d.amount for d in sums.owed_to_shop(facts, name)) if sees_bills else 0.0
        owes = [("Owes now", rupees(owed))] if sees_bills else []
        args: Dict[str, Any] = {"customer": name, "customer_id": customer_id}
        said = form.words.lower()
        if not form.amount and re.search(r"stop|block|hold|band|bandh|pause|no more", said):
            return Card(f"Stop credit for {name}", {**args, "credit_hold": True}, [("Credit sales", "Stopped"), *owes])
        if not form.amount and re.search(r"allow|resume|release|unblock|start|chalu|shuru|open", said):
            return Card(f"Allow credit for {name}", {**args, "credit_hold": False}, [("Credit sales", "Allowed"), *owes])
        if not form.amount:
            return Missing("amount", say(f"**{name}** ki udhaar limit kitni rakhni hai?" + (f" Abhi **{rupees(owed)}** lena hai." if sees_bills else ""), f"What should **{name}**'s credit limit be?" + (f" They owe **{rupees(owed)}** now." if sees_bills else "")))
        return Card(
            f"Set credit limit for {name}", {**args, "credit_limit": round(form.amount, 2)}, [("Limit", rupees(form.amount)), *owes],
            warning="They already owe more than this, so new credit sales will be blocked." if form.amount < owed else "",
        )


class SetSupplier(Action):
    name = "set_supplier"
    does = "edit products"
    permission = "canEditProducts"
    feature = "suppliers"
    confirm = "Set supplier"
    example = "set supplier of Tata Salt to Metro"

    def settle(self, form: Form, facts: InventoryFacts, sees_bills: bool = True) -> Outcome:
        rows, problem = products_of(Form(things=form.things), facts)
        if problem is not None:
            return problem
        if not rows:
            return Missing("things", say("Kaunsi cheez?", "Which product?"))
        said = form.supplier or form.party
        supplier, choices = names_for(facts).one("supplier", said) if said else ("", [])
        if not supplier:
            lead = say(f"**{said}** naam ka supplier nahi hai. ", f"**{said}** is not saved as a supplier. ") if said and not choices else ""
            return Missing("supplier", lead + say(f"**{rows[0].name}** kaunsa supplier deta hai?", f"Who supplies **{rows[0].name}**?"), [{"name": n} for n in (choices or facts.supplier_names)[:MAX_OPTIONS]])
        return Card(
            f"Set supplier to {supplier}", {"supplier": supplier, "products": [{"product_id": p.id, "name": p.name} for p in rows]},
            [("Product" if len(rows) == 1 else "Products", ", ".join(p.name for p in rows)), ("Supplier now", rows[0].vendor_name or "None")],
        )


class SetCategory(Action):
    name = "set_category"
    does = "edit products"
    permission = "canEditProducts"
    confirm = "Move"
    example = "move Parle-G to the Snacks category"

    def settle(self, form: Form, facts: InventoryFacts, sees_bills: bool = True) -> Outcome:
        rows, problem = products_of(Form(things=form.things), facts)
        if problem is not None:
            return problem
        if not rows:
            return Missing("things", say("Kaunsi cheez?", "Which product?"))
        category, choices = names_for(facts).one("category", form.category) if form.category else ("", [])
        if not category:
            return Missing("category", say(f"**{rows[0].name}** kaunsi category mein rakhna hai?", f"Which category is **{rows[0].name}** for?"), [{"name": n} for n in (choices or facts.category_names)[:MAX_OPTIONS]])
        rows = [p for p in rows if p.category != category]
        if not rows:
            return Refuse(say(f"Yeh pehle se **{category}** mein hai.", f"That is already in **{category}**."))
        return Card(
            f"Move to {category}",
            {"category": category, "category_id": (facts.category_by_name(category) or {}).get("id", ""), "products": [{"product_id": p.id, "name": p.name} for p in rows]},
            [("Product" if len(rows) == 1 else "Products", ", ".join(p.name for p in rows)), ("Category now", rows[0].category or "None")],
        )


class ReportDamage(Action):
    name = "report_damage"
    does = "report damage"
    permission = "canDamage"
    feature = "damage"
    confirm = "Report damage"
    example = "2 Tata Salt damaged"

    def settle(self, form: Form, facts: InventoryFacts, sees_bills: bool = True) -> Outcome:
        rows, problem = products_of(Form(things=form.things), facts)
        if problem is not None:
            return problem
        if not rows:
            return Missing("things", say("Kya kharab hua?", "Which product was damaged?"))
        p = rows[0]
        if p.quantity <= 0:
            return Refuse(say(f"**{p.name}** pehle se khatam hai, isliye kuch kam nahi karna.", f"There is no **{p.name}** left, so there is nothing to take off."))
        whole, problem = whole_number(form.things[0].qty, p)
        if problem is not None:
            return problem
        n = whole * packs_of(p, form.things[0].unit)
        if not n:
            return Missing("quantity", say(f"**{p.name}** kitne kharab hue? Aapke paas {p.quantity} hain.", f"How many **{p.name}** were damaged? You have {p.quantity}."))
        held = {k: v for k, v in p.location_quantities.items() if k and v > 0} or {p.location: p.quantity}
        place = names_for(facts).one("place", form.place)[0] if form.place else ""
        if not place and len(held) == 1:
            place = next(iter(held))
        if not place:
            return Missing("place", say(f"**{n}** kahan kharab hue?", f"Where were the **{n}** damaged?"), [{"name": k, "stock": v} for k, v in held.items()])
        if n > held.get(place, 0):
            return Missing("quantity", say(f"{place} mein **{p.name}** sirf **{held.get(place, 0)}** hain. Kitne kharab hue?", f"{place} has only **{held.get(place, 0)}** of **{p.name}**. How many were damaged?"))
        said = hearing.plain(form.words)
        reason = next((label for pattern, label in (("expir", "Expired"), ("leak", "Leaked"), ("spoil|kharab|sad|rott", "Spoiled"), ("brok|break|toot|tut|phat", "Broken")) if re.search(pattern, said)), "Damaged")
        return Card(
            f"Write off {n} {p.name}", {"product_id": p.id, "product": p.name, "quantity": n, "location": place, "reason": reason},
            [("Place", place), ("Stock", f"{p.quantity} → {p.quantity - n}"), ("Reason", reason), *([("Loss", rupees(n * p.cost_price) if p.cost_price else "Buying price not set")] if who.may(*who.COSTS) else [])],
        )


class RemindCustomer(Action):
    name = "remind_customer"
    does = "see what customers owe"
    permission = "canViewInvoices"
    feature = "invoices"
    confirm = "Open WhatsApp"
    example = "remind Sharma to pay"

    def settle(self, form: Form, facts: InventoryFacts, sees_bills: bool = True) -> Outcome:
        name, problem = _party(form, facts)
        if problem is not None:
            return problem
        if not name:
            owing = _owing(facts)
            return Missing("party", say("Kisko yaad dilana hai?", "Who should I remind?"), owing) if owing else Refuse(say("Abhi kisi se kuch lena baaki nahi hai.", "Nobody owes you anything right now."))
        due = next(iter(sums.owed_to_shop(facts, name)), None)
        if due is None:
            return Refuse(say(f"**{name}** se abhi kuch lena baaki nahi hai, isliye yaad dilane ki zaroorat nahi.", f"**{name}** owes nothing right now, so there is nothing to remind them about."))
        late = sum(1 for b in due.bills if b.days_late())
        return Card(
            f"Remind {name} on WhatsApp", {"customer": _called(facts, name), "customer_id": _customer_id(facts, name), "total_due": due.amount, "overdue_count": late},
            [("Owes", rupees(due.amount)), ("Late", (f"{late} of {len(due.bills)} bills" if len(due.bills) > 1 else "Yes") if late else "Not yet"),
             ("You send it", "I write the message and open WhatsApp")],
        )


class StartBill(Action):
    name = "start_bill"
    does = "create bills"
    permission = "canCreateInvoices"
    feature = "invoices"
    confirm = "Open the bill"
    example = "bill Sharma for 2 milk and 3 salt"

    def settle(self, form: Form, facts: InventoryFacts, sees_bills: bool = True) -> Outcome:
        names, items, unclear, short = names_for(facts), [], [], []
        for thing in form.things:
            found = names.find(thing.name)
            if found.status != "one":
                unclear.append(thing.name)
                continue
            p, qty = found.products[0], thing.qty or 1
            if qty != int(qty):
                unclear.append(f"{num(qty)} {thing.unit} {p.name}".replace("  ", " "))      # bills count whole pieces
                continue
            n = int(qty) * packs_of(p, thing.unit)
            items.append({"product_id": p.id, "name": p.name, "quantity": n})
            if p.available_qty < n:
                short.append(p.name)
        name, choices = names.one("customer", form.party) if form.party else ("", [])
        if choices:
            return Missing("party", say(f"Kaunsa **{form.party}**?", f"Which **{form.party}**?"), [{"name": c} for c in choices[:MAX_OPTIONS]])
        warnings = []
        if form.party and not name:
            warnings.append(f"I can't find a customer called {form.party}, so pick them on the bill.")
        if unclear:
            warnings.append(f"Add these on the bill yourself: {', '.join(unclear)}.")
        if short:
            warnings.append(f"Not enough in stock: {', '.join(short)}.")
        return Card(
            f"New bill for {name}" if name else "New bill", {"customer": _called(facts, name), "customer_id": _customer_id(facts, name) if name else "", "items": items},
            [("Items", ", ".join(f"{i['quantity']} × {i['name']}" for i in items) or "Add them on the bill"), ("Next", "Opens the bill filled in, for you to check and save")],
            warning=" ".join(warnings),
        )


ACTIONS: Tuple[Action, ...] = (
    RemindCustomer(), SetCredit(), AddCustomer(), SetSupplier(), AddSupplier(), SetCategory(), AddCategory(),
    ChangePrice(), ReportDamage(), StartBill(), RecordPayment(), AddExpense(),
)
BY_NAME: Dict[str, Action] = {a.name: a for a in ACTIONS}


def catalogue() -> List[Dict[str, str]]:
    """What ``actions.json`` holds: the contract with the app."""
    return [
        {"name": a.name, "permission": a.permission, "feature": a.feature, "confirm": a.confirm, "example": a.example}
        for a in sorted(ACTIONS, key=lambda a: a.name)
    ]
