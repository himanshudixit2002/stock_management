"""A helper without "View Invoices" learns nothing about sales, profit or who owes what.

The app hides these pages from them. Nova answers anything she is asked, so she is the way
around it, unless every way is closed: the answer, the chips under it, the figures behind it,
the voice, and what a model is told.
"""

import json
import re
from pathlib import Path

import asks
import phrases
import pytest
from conftest import Talk, ago, bill, customers, everything, moved, open_shop, product, sold, words_of

# Amounts and a name that stand nowhere else in this shop.
SECRETS = ["Khushboo", "91,234", "91234", "45,617", "45617", "7,321", "7321", "4,642", "4642", "98,555", "98555", "INV-SECRET", "Hidden Supplier Co", "3,456", "3456"]
HELPER = ("canViewProducts", "canAdjustStock")
REPOSITORY = Path(__file__).resolve().parents[2]
EXPENSE = {"category": "rent", "amount": 3456, "status": "paid"}


@pytest.fixture
def shop():
    return open_shop(
        [product("Tea", 3, price=45, cost=30, min_threshold=10), product("Salt", 50, price=20, cost=25), product("Old Mug", 40, price=90, cost=60)],
        customers=customers("Khushboo", "Asha"), expenses=[{**EXPENSE, "expenseDate": ago(0)}],
        invoices=[
            bill(sold("tea", 1, 91234, 45617), to="Khushboo", paid=0, due=-9, days=12, invoiceNumber="INV-SECRET"), bill(sold("tea", 1, 7321, 2679), to="Khushboo", how="upi"),
            bill(sold("tea", 1, 98555), invoiceType="purchase", vendorId="v", vendorName="Hidden Supplier Co", paid=0),
        ],
        transactions=[moved("tea", 3, days=d) for d in range(1, 40)],
    )


def leaks(reply):
    # Not the time and the number of a card: "3456" turns up in one of those now and then.
    found = re.sub(r'"(?:as_of|action_id|expires_at)": "[^"]*"', "", everything(reply))
    return [s for s in SECRETS if s in found]


LINES = [
    "aaj ki bikri", "aaj ka profit", "how much did i earn today", "sales this month", "who owes me money", "who is late to pay", "khushboo ka udhaar", "khushboo ka khata", "best sellers",
    "what sells least", "how many bills today", "how much money did i get today", "whom do i have to pay", "how is my shop doing", "summary", "hello", "namaste", "kya kam hai", "what should i order",
    "what is my stock worth", "tea kitna hai", "tell me about tea", "how many tea sold", "how much do i earn on each tea", "dead stock", "what sells at a loss", "help", "bye", "thanks", "who are you",
    "remind khushboo to pay", "khushboo ne 500 diye", "bill khushboo", "khushboo", "show all products", "what is on order", "aaj kya aaya", "INV-SECRET",
]


@pytest.mark.parametrize("line", LINES)
def test_nothing_about_bills_reaches_a_helper(shop, line):
    talk = Talk(can=HELPER)
    replies = [talk(line)]
    replies += [talk(chip["prompt"]) for chip in [*(replies[0]["suggestions"] or []), *(replies[0]["actions"] or [])] if chip.get("prompt")]
    replies.append(talk("haan"))
    assert not [s for r in replies for s in leaks(r)]


def test_the_owner_is_told_all_of_it(shop):
    """Or the test above would prove nothing."""
    said = " ".join(everything(Talk()(line)) for line in LINES)
    assert not [s for s in ("Khushboo", "91,234", "7,321", "4,642", "98,555", "INV-SECRET", "Hidden Supplier Co") if s not in said]


BILLS_ONLY = {"sales", "earned", "best_sellers", "slow_sellers", "bills", "buyers", "owed", "i_owe", "paid_in"}


@pytest.mark.parametrize("about", [a for a in asks.ABOUT if a != "grow"])
def test_no_question_about_anything_gets_it_out(shop, about):
    """However it is narrowed, grouped or ranked."""
    for more in ({}, {"things": [{"name": "Tea"}]}, {"party": "Khushboo"}, {"per": "customer"}, {"per": "day", "when": "last_days", "days": 30}, {"rank": "most", "per": "product"}):
        phrases.forget()
        reply = Talk(can=HELPER)("zara batao na yeh kya hai", read={"do": "look", "about": about, **more})
        assert not leaks(reply), (about, more)
        if about in BILLS_ONLY and not more:
            assert "View Invoices" in reply["answer"] and not reply["items"] and not reply["visual"]


# Was wrong once. answers._grow adds 'Collect late payments' with the amount and the name for everybody: answers.answer asks for no permission for it
@pytest.mark.parametrize("line", ["how can i earn more", "how do i grow my business", "kamai kaise badhegi"])
def test_how_to_earn_more_does_not_name_who_owes(shop, line):
    assert not leaks(Talk(can=HELPER)(line))


# Was wrong once. nova.written falls back on answers._grow when the model is away: the same leak
def test_advice_without_a_model_does_not_name_who_owes(shop):
    assert not leaks(Talk(can=HELPER)("should i do something about the shop", maybe={"do": "advice"}))


# Was wrong once. actions.RecordPayment and SetCredit ask for their own permission only, and show what a customer owes. firestore.rules lets nobody read a bill without canViewInvoices
@pytest.mark.parametrize("line, form, can", [
    ("payment aaya hai", {"do": "payment"}, "canRecordPayments"), ("khushboo ne 500 diye", {"do": "payment", "party": "Khushboo", "amount": 500}, "canRecordPayments"),
    ("khushboo ki udhaar limit badalni hai", {"do": "credit", "party": "Khushboo"}, "canManageCreditLimits"),
])
def test_noting_a_payment_does_not_tell_what_is_owed(shop, line, form, can):
    reply = Talk(can=(*HELPER, can))(line, maybe=form)
    assert not [s for s in leaks(reply) if s != "Khushboo"]


@pytest.mark.parametrize("line, form", [
    ("should i order 100 tea", {"do": "advice", "about": "to_buy", "things": [{"name": "Tea", "qty": 100}]}), ("why is tea not selling", {"do": "advice", "things": [{"name": "Tea"}]}),
    ("why did sales go down", {"do": "advice", "about": "sales"}), ("why is my profit falling", {"do": "advice", "about": "earned"}), ("is tea a good thing to sell", {"do": "advice", "things": [{"name": "Tea"}]}),
    ("what should i do in the shop today", {"do": "advice"}), ("is Hidden Supplier Co any good", {"do": "advice", "supplier": "Hidden Supplier Co"}),
])
def test_what_a_model_is_told_for_an_advice_has_no_bills_in_it(shop, line, form):
    """What it is not told it cannot say."""
    talk = Talk(can=HELPER)
    reply = talk(line, read=form, writes="Yes, do that.")
    figures = [sent.replace(line, "") for purpose, sent in talk.asked if purpose == "advice"]
    assert not leaks(reply) and not [s for sent in figures for s in SECRETS if s in sent]


def test_a_bill_can_be_asked_about_with_the_permission_alone(shop):
    reply = Talk(can=("canViewInvoices",))("khushboo ka udhaar")
    assert "₹91,234" in words_of(reply)


def test_the_steps_shown_do_not_count_the_bills(shop):
    assert "bills" not in json.dumps(Talk(can=HELPER)("tea kitna hai")["trace"]) and "3 bills" in json.dumps(Talk()("tea kitna hai")["trace"])


# ---------------------------------------------------------------------------
# What the shop spends
# ---------------------------------------------------------------------------


def test_expenses_have_a_permission_of_their_own(shop):
    refused = Talk(can=("canViewInvoices",))("is mahine kitna kharcha hua")
    assert "3,456" not in everything(refused) and "View Expenses" in refused["answer"]
    for can in ("canViewExpenses", "canManageExpenses"):
        assert "₹3,456" in words_of(Talk(can=(can,))("is mahine kitna kharcha hua"))


# ---------------------------------------------------------------------------
# Nothing is offered that is refused a moment later
# ---------------------------------------------------------------------------

REFUSED = re.compile(r"not allowed|ijazat nahi|View Invoices|Admin se", re.IGNORECASE)


# Was wrong once. the offer and the buttons do not know who asks: '10 Tea mangwa loon?' - 'Haan' - 'Aapko iski ijazat nahi hai'. The server before this one left them out
@pytest.mark.parametrize("line", ["kya kam hai", "tea kitna hai", "what should i order", "how do i grow my business"])
def test_nobody_is_asked_whether_to_do_what_they_may_not(shop, line):
    talk = Talk(can=("canViewProducts",))
    reply = talk(line)
    pressed = [Talk(can=("canViewProducts",))(b["prompt"]) for b in reply["actions"] or [] if b.get("prompt")]
    assert not [r["answer"] for r in (*pressed, talk("haan")) if REFUSED.search(r["answer"])]


# Was wrong once. the same with bills: who may see them and not take money is shown the button 'Record payment'
def test_a_button_for_a_payment_is_for_who_may_take_one(shop):
    buttons = Talk(can=("canViewInvoices",))("who owes me money")["actions"]
    assert not [b for b in buttons if "payment" in b.get("prompt", "")]


# Was wrong once. chips.after does not know who asks: 'how much did i sell today' and 'who owes me money' are shown to a helper who hears each time that they may not
@pytest.mark.parametrize("line", ["hello", "how is my shop doing", "aaj ki bikri"])
def test_what_is_there_to_tap_is_something_they_may_ask(shop, line):
    for chip in Talk(can=HELPER)(line)["suggestions"] or []:
        assert not REFUSED.search(Talk(can=HELPER)(chip["prompt"])["answer"]), chip


# ---------------------------------------------------------------------------
# What goods cost, and what is earned with them
# ---------------------------------------------------------------------------

# The app's own role "Staff" (role_model.dart), as far as Nova knows it.
STAFF = ("canViewProducts", "canStockIn", "canStockOut", "canDamage", "canTransfer", "canViewInvoices", "canCreateInvoices", "canRecordPayments", "canViewExpiryAlerts")
# What tea, mugs and salt cost, what one of them leaves, what is stuck in the mugs, and what was earned.
COSTS = ["31.37", "13.63", "61.19", "28.81", "2,447", "2447", "27.43", "7.43", "40.89", "30.3%", "32.0%"]
ASKS = [
    "tea ka kharid rate", "tea kitne ka padta hai", "how much do i earn on each tea", "aaj ka profit", "how much did i earn today", "profit this month", "what sells at a loss",
    "which products earn least", "which products earn most", "dead stock", "what do i have too much of", "what is my stock worth", "how is my shop doing", "how do i grow my business",
    "tell me about tea", "best sellers", "sales this month", "aaj ki bikri", "kitna tea bika", "show all products", "hello", "what should i order", "kya kam hai",
]
READ = [
    ("which category leaves the most", {"about": "profit_each", "per": "category", "rank": "most"}), ("what did i pay for all my stock", {"about": "worth", "buying": True}),
    ("sales by category please", {"about": "sales", "per": "category"}), ("sales by day please", {"about": "sales", "when": "last_days", "days": 30}), ("which customer brings the most", {"about": "earned", "per": "customer"}),
    ("tea or mug which is better", {"about": "details", "things": [{"name": "Tea"}, {"name": "Old Mug"}]}), ("which costs under 30", {"about": "cost", "below": 30}), ("sales of this month and last month", {"about": "sales", "when": "this_month"}),
]


@pytest.fixture
def priced():
    return open_shop(
        [product("Tea", 50, price=45, cost=31.37), product("Old Mug", 40, price=90, cost=61.19), product("Salt", 30, price=20, cost=27.43)],
        customers=customers("Asha"), invoices=[bill(sold("tea", 3, 45, 31.37), to="Asha")], transactions=[moved(p, 2, days=d) for p in ("tea", "salt") for d in range(1, 40)],
    )


def prices_in(reply):
    found = re.sub(r'"(?:as_of|action_id|expires_at)": "[^"]*"', "", everything(reply))
    return [s for s in COSTS if s in found]


@pytest.mark.parametrize("line", ASKS)
def test_a_helper_is_not_told_what_goods_cost(priced, line):
    talk = Talk(can=STAFF)
    reply = talk(line)
    replies = [reply, talk("haan"), *(Talk(can=STAFF)(c["prompt"]) for c in [*(reply["suggestions"] or []), *(reply["actions"] or [])] if c.get("prompt"))]
    assert not [s for r in replies for s in prices_in(r)]
    assert "no buying price" not in reply["answer"].lower()      # there is one, and it is not for them


@pytest.mark.parametrize("line, form", READ)
def test_nor_when_it_is_asked_in_another_way(priced, line, form):
    phrases.forget()
    assert not prices_in(Talk(can=STAFF)(line, maybe={"do": "look", **form}))


def test_the_owner_sees_every_one_of_them(priced):
    """Or the two tests above would prove nothing."""
    said = " ".join(everything(Talk()(line)) for line in ASKS)
    assert not [s for s in ("31.37", "13.63", "2,447", "27.43", "40.89") if s not in said]


@pytest.mark.parametrize("line", ["aaj ka profit", "tea ka kharid rate", "what sells at a loss", "how much do i earn on each tea"])
def test_they_are_told_whom_to_ask(priced, line):
    assert "See buying prices" in Talk(can=STAFF)(line)["answer"]


def test_who_changes_prices_sees_the_buying_price_and_not_the_profit_of_the_shop(priced):
    """As in the app: "You buy at" is on the page of a product, the profit on the Reports page."""
    editor = (*STAFF, "canEditProducts", "canViewCosts")
    assert "31.37" in Talk(can=editor)("tea ka kharid rate")["answer"]
    assert "40.89" not in everything(Talk(can=editor)("aaj ka profit")) and "40.89" not in everything(Talk(can=editor)("sales this month"))


def test_who_sees_the_reports_without_the_buying_prices_hears_no_profit(priced):
    """The two are different switches now, and profit is one step from what goods cost."""
    clerk = (*STAFF, "canViewReports", "canEditProducts")
    for line in ASKS:
        assert not prices_in(Talk(can=clerk)(line)), line


@pytest.mark.parametrize("role, own, sees", [
    # Saved before there was a switch for it: as it was.
    ({"canEditProducts": True}, {}, True), ({"canViewReports": True}, None, True), ({"canStockIn": True}, {}, False),
    ({"canStockIn": True}, {"canViewReports": True}, True), (None, None, False),
    # Said for the role, and said for one person.
    ({"canViewReports": True, "canViewCosts": False}, {}, False), ({"canViewCosts": True}, {}, True),
    ({"canViewCosts": True}, {"canViewCosts": False}, False), ({"canViewCosts": False}, {"canViewCosts": True}, True),
    ({"canViewCosts": False, "canViewReports": True}, {"canStockIn": True}, False),
])
def test_who_sees_what_goods_cost(role, own, sees):
    import who

    assert who.sees_costs(role, own) is sees


def test_the_switch_of_the_role_counts_on_the_server_too(api, cloud):
    from conftest import saved

    cloud.open("asha_shop", saved("Old Mug", 40, 90, 61.19), transactions=[moved("tea", 2, days=d) for d in range(1, 40)])
    cloud.member("asha_shop", "ravi", *STAFF, "canViewReports")
    import auth

    assert auth._permissions_for("ravi", "asha_shop").get("canViewCosts") is True


def test_nobody_changes_a_buying_price_they_do_not_see(priced):
    form = {"do": "price", "things": [{"name": "Tea"}], "buying": True, "amount": 33}
    refused = Talk(can=(*STAFF, "canEditProducts"))("tea ka kharid rate 33 karo", maybe=form)
    assert not refused["pending_action"] and not prices_in(refused)
    assert Talk(can=(*STAFF, "canEditProducts", "canViewCosts"))("tea ka kharid rate 33 karo", maybe=form)["pending_action"]


def test_the_card_for_damage_leaves_the_loss_out(priced):
    form = {"do": "damage", "things": [{"name": "Old Mug", "qty": 2}]}
    assert "122.38" in everything(Talk()("2 old mug toot gaye", maybe=form)["pending_action"])
    card = Talk(can=STAFF)("2 old mug toot gaye", maybe=form)["pending_action"]
    assert card and "122.38" not in everything(card) and not [f for f in card["fields"] if f["label"] == "Loss"]


def test_a_model_is_not_told_either(priced):
    talk = Talk(can=STAFF)
    for line, form in (("should i keep selling old mug here", {"do": "advice", "things": [{"name": "Old Mug"}]}), ("what do you think of my shop then", {"do": "advice"}), ("if i sell tea at 40 what do i earn", {"do": "advice", "about": "price", "things": [{"name": "Tea"}], "amount": 40})):
        assert not prices_in(talk(line, maybe=form, writes="Keep it."))
    assert not [s for purpose, sent in talk.asked if purpose == "advice" for s in COSTS if s in sent]


def test_the_home_page_of_older_apps_is_no_way_around_it(api, cloud):
    from conftest import saved

    cloud.open("asha_shop", saved("Old Mug", 40, 90, 61.19), saved("Tea", 50, 45, 31.37), saved("Salt", 30, 20, 27.43), transactions=[moved(p, 2, days=d) for p in ("tea", "salt") for d in range(1, 40)], company={"settings": {"billing": {"currencySymbol": "$"}}})
    cloud.member("asha_shop", "asha", role="owner")
    cloud.member("asha_shop", "ravi", *STAFF)
    told = {who: api.client.get("/api/agent/anomalies", headers=api.headers(who, "asha_shop")).json()["anomalies"] for who in ("asha", "ravi")}
    assert {(row["product_name"], row["description"]) for row in told["asha"]} == {("Old Mug", "Nobody buys it. $2,447.60 is stuck in it."), ("Salt", "You sell it for less than you pay for it.")}
    assert [(row["product_name"], row["description"]) for row in told["ravi"]] == [("Old Mug", "Nobody buys it.")]


def test_every_permission_is_one_the_app_knows():
    """A name with a spelling mistake is a door that never opens, or never closes."""
    import actions
    import changes
    import who

    with open(REPOSITORY / "lib" / "config" / "permissions.dart", encoding="utf-8") as handle:
        known = set(re.findall(r"= '(can\w+)';", handle.read()))
    used = {*changes.NEEDS.values(), *(p for a in actions.ACTIONS for p in (a.permission, a.also) if p), *who.BILLS, *who.COSTS, *who.EXPENSES, *who.ORDER}
    assert len(known) > 80 and used <= known, used - known
