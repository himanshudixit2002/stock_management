"""A big shop is answered as well: 2,000 products, 5,000 bills, 20,000 moves of stock.

The limits are generous, ten times and more of what it takes. They are here to catch a list
walked through for every row of another list, and not a slow afternoon of the machine.
"""

import random
import time

import pytest
from conftest import SHOP, Talk, bill, customers, moved, open_shop, product, sold, stock, words_of

BRANDS = "Amul Tata Parle Britannia Dabur Nestle Haldiram Patanjali Everest Fortune Colgate Dettol Lux Surf Vim Rin Boat Philips Havells Asian Cello Milton Classmate Reynolds Cipla".split()
KINDS = "Salt Milk Biscuit Soap Tea Coffee Oil Atta Rice Dal Sugar Ghee Noodles Chips Juice Bulb Wire Paint Pen Notebook Bottle Tablet Syrup Cream Shampoo Toothpaste Honey Jam Pickle Papad".split()


@pytest.fixture(scope="module")
def big():
    """What goes into the shop, made once."""
    luck = random.Random(1)
    products = [product(f"{BRANDS[n % 25]} {KINDS[n // 25 % 30]} {(n // 750 + 1) * 100}g", luck.randint(0, 90), luck.randint(10, 500), id=f"p{n}", category=KINDS[n // 25 % 30], location_quantities={}) for n in range(2000)]
    for p in products:
        p["location_quantities"] = {"Shop": p["stock"]}
    people = [f"{first} {last}" for first in BRANDS for last in ("Traders", "Stores", "Mart", "Bhandar", "Agencies", "Medical", "Sweets", "Hardware")]
    bills = [bill(*[sold(f"p{luck.randrange(2000)}", luck.randint(1, 5), 100, 70) for _ in range(3)], days=luck.uniform(0, 300), to=luck.choice(people) if luck.random() < 0.4 else "", paid=luck.choice([None, None, 0])) for _ in range(5000)]
    moves = [moved(f"p{luck.randrange(2000)}", luck.randint(1, 5), days=luck.uniform(0, 119)) for _ in range(20000)]
    return {"products": products, "invoices": bills, "customers": customers(*people), "transactions": moves}


def took(work):
    began = time.perf_counter()
    result = work()
    return time.perf_counter() - began, result


def test_a_big_shop_is_read_answered_and_changed_without_a_long_wait(big):
    reading, _ = took(lambda: open_shop(**big))
    assert reading < 15, reading
    talk, slow = Talk(), {}
    first, reply = took(lambda: talk("amul salt 100g kitna hai"))
    assert first < 5 and "Amul Salt 100g" in words_of(reply)
    for line in ("kya kam hai", "best sellers", "sales this month", "who owes me money", "what is my stock worth", "dead stock", "what should i order", "amul traders ka udhaar", "stock worth by category", "how is my shop doing", "hello",
                 "how do i grow my business", "show all products", "what sells at a loss", "5 vim soap 200g add karo", "haan"):
        slow[line], reply = took(lambda said=line: talk(said))
        assert reply["answer"]
    for form in ({"about": "sales", "per": "customer", "when": "last_days", "days": 300}, {"about": "sales", "per": "product", "rank": "most", "when": "all"}, {"about": "earned", "when": "last_days", "days": 300}, {"about": "low", "category": "Salt"}):
        slow[str(form)], _ = took(lambda f=form: talk("dekho na yaar zara", maybe={"do": "look", **f}))
    assert max(slow.values()) < 3, sorted(slow.items(), key=lambda kv: -kv[1])[:3]
    assert stock(SHOP, "Vim Soap 200g") >= 5


def test_the_model_is_not_sent_two_thousand_names(big):
    """Each word of it costs money and time."""
    open_shop(**{**big, "invoices": [], "transactions": []})
    talk = Talk()
    talk("arre wo amul wala namak hai na uska batao", read={"do": "unsure"})
    sent = talk.asked[-1][1]
    assert len(sent) < 6000 and "Amul Salt 100g" in sent
