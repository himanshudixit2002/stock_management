"""Which product, which customer. Not sure is a question, and not there is said.

Stock put on a similar product is worse than none: two counts are wrong then, and nobody
knows why.
"""

import random

import pytest
from conftest import SHOP, Talk, bill, card_of, customers, everything, open_shop, options_of, product, sold, stock, words_of
from evals import kirana, medical
from facts import fact_store
from names import names_for

MAGGI, MILK, BUTTER, GHEE = "Maggi 2-Minute Noodles 70g", "Amul Milk 1L", "Amul Butter 500g", "Amul Ghee 500ml"
FIVE_AMUL = {"do": "stock_in", "things": [{"name": "amul", "qty": 5}]}


@pytest.fixture
def talk(grocery):
    return Talk(grocery)


# ---------------------------------------------------------------------------
# Several fit
# ---------------------------------------------------------------------------


def test_with_three_of_amul_it_is_asked_which(talk, grocery):
    asked = talk("amul 5 aa gaye", read=FIVE_AMUL)
    assert asked["pending_action"] is None and asked["response_kind"] == "clarification"
    assert set(options_of(asked)) == {MILK, BUTTER, GHEE}
    assert all(o["barcode"] and o["stock"] is not None for o in asked["clarification_options"])


@pytest.mark.parametrize("chosen", [MILK, BUTTER, GHEE])
@pytest.mark.parametrize("line", ["amul 5 aa gaye", "5 amul aaye hain bhai", "amul ke 5 packet add karo"])
def test_the_model_does_not_choose_for_them(talk, line, chosen):
    asked = talk(line, read={"do": "stock_in", "things": [{"name": chosen, "qty": 5}]})
    assert asked["pending_action"] is None and set(options_of(asked)) == {MILK, BUTTER, GHEE}


def test_two_words_that_leave_one_are_enough(talk):
    assert card_of(talk("amul ghee ke 5 aaye hain", read={"do": "stock_in", "things": [{"name": GHEE, "qty": 5}]}))["product_name"] == GHEE
    # Its Hindi name is what told the model which.
    assert card_of(talk("amul makhan 5 aaya hai", read={"do": "stock_in", "things": [{"name": BUTTER, "qty": 5}]}))["product_name"] == BUTTER


def answers_to_which():
    """Every way to answer "which Amul?" and the place in the list it stands for (None: the ghee)."""
    return [("the second one", 1), ("doosra", 1), ("pehla wala", 0), ("second one", 1), ("last one", -1), ("3rd", 2), ("aakhri wala", -1), ("ghee", None), ("ghee wala", None), ("amul ghee", None), (GHEE, None), ("BCGHEE", None), ("घी", None)]


@pytest.mark.parametrize("said, at", answers_to_which())
def test_the_question_which_is_answered_in_any_way(talk, said, at):
    options = options_of(talk("5 amul add karo"))
    card = card_of(talk(said, maybe={"do": "stock_in", "things": [{"name": GHEE, "qty": 5}]}))
    assert card["product_name"] == (GHEE if at is None else options[at]) and card["args"]["qty_change"] == 5


@pytest.mark.parametrize("said", ["the ninth one", "haan", "hmm", "kuch bhi", "amul"])
def test_an_answer_that_fits_none_of_them_moves_nothing(talk, said):
    talk("5 amul add karo")
    reply = talk(said, maybe={"do": "unsure"})
    assert reply["pending_action"] is None and reply["answer"]
    assert talk("haan", maybe={"do": "unsure"})["executed_actions"] == []


def test_after_a_few_misses_it_offers_a_way_that_cannot_fail(talk):
    talk("maggi add karna tha", read={"do": "stock_in", "things": [{"name": MAGGI}]})
    replies = [talk("0") for _ in range(3)]
    assert all(r["response_kind"] == "clarification" and options_of(r) for r in replies)
    assert "tap" in replies[-1]["answer"].lower() and "tap" not in replies[0]["answer"].lower()


def test_a_question_about_several_shows_each_of_them(talk):
    """To look, "which one?" would only be one more question."""
    reply = talk("amul kitna hai")
    assert {MILK, BUTTER, GHEE} <= {i["name"] for i in reply["items"]}
    assert "26" in words_of(reply)                          # 6 + 11 + 9


# Was wrong once. changes.answered goes back to the name of the option that was tapped: with two of one name it finds both again, and the request is lost
@pytest.mark.parametrize("tap", ["700002", "the second one"])
def test_two_of_the_same_name_are_told_apart_by_the_tap(tap):
    """The app sends the barcode of the one that was tapped."""
    open_shop([product("Cotton Roll", 90, id="a", barcode="700001"), product("Cotton Roll", 16, id="b", barcode="700002")])
    talk = Talk()
    assert len(options_of(talk("12 cotton roll add karo"))) == 2
    card = card_of(talk(tap, maybe={"do": "stock_in", "things": [{"name": "Cotton Roll", "qty": 12}]}))
    assert (card["product_id"], card["args"]["qty_change"]) == ("b", 12)


# ---------------------------------------------------------------------------
# Not there
# ---------------------------------------------------------------------------

NOT_THERE = [
    "frooti", "pepsi", "iphone", "nutella", "dairy milk", "milky bar", "amul cheese", "parle monaco", "maggi ketchup", "dettol liquid", "vicks", "horlicks",
    "surf blue", "tata tea", "lux", "closeup", "good knight", "red bull", "clinic all clear", "sugar free", "salted peanuts", "ice cream", "oil paint", "rice cooker",
]


@pytest.mark.parametrize("name", NOT_THERE)
def test_what_is_not_there_is_never_replaced_by_something_similar(talk, grocery, name):
    looked = talk(f"{name} kitna hai", maybe={"do": "look", "about": "stock", "things": [{"name": name}]})
    assert "nahi" in words_of(looked) and not looked["items"]
    reply = talk(f"20 {name} aaye hain bhai", maybe={"do": "stock_in", "things": [{"name": name, "qty": 20}]})
    assert reply["pending_action"] is None and not options_of(reply)
    ordered = talk(f"{name} mangwa do 5", maybe={"do": "order", "things": [{"name": name, "qty": 5}]})
    assert ordered["pending_action"] is None


def test_what_is_not_there_can_be_added(talk):
    reply = talk("20 frooti aaye hain bhai", read={"do": "stock_in", "things": [{"name": "frooti", "qty": 20}]})
    assert "Frooti" in reply["answer"]
    assert reply["suggestions"] and "frooti" in reply["suggestions"][0]["prompt"].lower()
    # Nobody sells a thing they never had.
    assert not talk("20 frooti bik gaye bhai", read={"do": "stock_out", "things": [{"name": "frooti", "qty": 20}]})["suggestions"]


def test_one_that_is_missing_does_not_let_the_others_through(talk, grocery):
    reply = talk("5 maggi aur 3 frooti aaye", read={"do": "stock_in", "things": [{"name": MAGGI, "qty": 5}, {"name": "frooti", "qty": 3}]})
    assert reply["pending_action"] is None and "Frooti" in reply["answer"]


def test_a_new_product_that_is_there_already_is_not_made_twice(talk):
    asked = talk("naya product vim bar jodo 20 rupaye 20 piece", read={"do": "new_product", "name": "vim bar", "amount": 20, "things": [{"name": "vim bar", "qty": 20}]})
    assert asked["pending_action"] is None and "pehle se hai" in words_of(asked)
    card = card_of(talk("haan, isi mein jodo"))
    assert (card["tool"], card["product_name"], card["args"]["qty_change"]) == ("update_stock", "Vim Bar 200g", 20)


def test_another_size_is_another_product(talk):
    reply = talk("naya product amul milk 500ml jodo 33 rupaye 10 piece", read={"do": "new_product", "name": "Amul Milk 500ml", "amount": 33, "things": [{"name": "Amul Milk 500ml", "qty": 10}], "place": "Dukaan"})
    assert card_of(reply)["args"]["name"] == "Amul Milk 500ml"


# ---------------------------------------------------------------------------
# Names as they are said and written
# ---------------------------------------------------------------------------

HEARD = {
    "meggie": MAGGI, "parlay ji": "Parle-G Biscuit 800g", "aashirvad ata": "Aashirvaad Atta 5kg", "call gate": "Colgate Strong Teeth 200g", "curcure": "Kurkure Masala Munch",
    "detol sop": "Dettol Soap 125g", "bislari vater": "Bisleri Water 1L", "sarf exel": "Surf Excel Detergent 1kg", "klinik plas": "Clinic Plus Shampoo 175ml", "red lebal": "Red Label Tea 500g",
    "haldiraam bhujia": "Haldiram Aloo Bhujia 200g", "wim bar": "Vim Bar 200g", "goodday": "Britannia Good Day Cashew", "tums up": "Thums Up 750ml", "डेटॉल सोप": "Dettol Soap 125g",
    "vim bar 200g": "Vim Bar 200g", "BCVIM": "Vim Bar 200g", "tour dal": "Toor Dal 1kg", "amool butter": BUTTER, "कुरकुरे": "Kurkure Masala Munch",
}


@pytest.mark.parametrize("said, name", HEARD.items())
def test_a_name_is_found_as_an_indian_accent_says_it(talk, said, name):
    looked = talk(f"{said} kitna hai", maybe={"do": "look", "about": "stock", "things": [{"name": said}]})
    assert [i["name"] for i in looked["items"]] == [name]


# Was wrong once. hearing.alike('maigi', 'maggi') is 0.73 and 0.78 is asked for: the examples hearing.py begins with are not found without the model
@pytest.mark.parametrize("said, name", [("maigi", MAGGI), ("मैगी", MAGGI), ("colget", "Colgate Strong Teeth 200g"), ("कोलगेट", "Colgate Strong Teeth 200g")])
def test_the_best_known_names_are_found_as_they_are_misheard(talk, said, name):
    assert [i["name"] for i in talk(f"{said} kitna hai", maybe={"do": "look", "about": "stock", "things": [{"name": said}]})["items"] or []] == [name]


SIMILAR = [
    ("cheeni", "Chana Dal 1kg"), ("chini", "MDH Chana Masala 100g"), ("frooti", "Kissan Mixed Fruit Jam 500g"), ("butter", "Duracell AA Battery"), ("pril", "Parle-G Biscuit 800g"),
    ("bond", "Band Aid Strips"),
]


# Was wrong once. names.find goes by sound alone from 0.78 on, and phrases._fills believes it: '20 cheeni aa gaye' opens a card for 20 Chana Dal, and no model is asked
@pytest.mark.parametrize("said, here", SIMILAR)
def test_a_word_that_only_sounds_like_a_product_is_not_that_product(said, here):
    """Cheeni is sugar. In a shop that has both, twenty of it went on the dal."""
    open_shop([product(here), product("Sugar 1kg"), product("Tata Salt 1kg")])
    assert Talk()(f"20 {said} aa gaye")["pending_action"] is None
    assert here not in Talk()(f"{said} kitna hai")["answer"]


# Was wrong once. names.find still goes by sound alone from 0.78 on. The model says 'frooti', because no such thing is in the list, and the code makes Kissan Mixed Fruit Jam of it
@pytest.mark.parametrize("said, here", [*SIMILAR[2:4], ("kela", "Coca Cola 750ml"), ("glucose", "Samsung Galaxy A15"), ("khilona", "Colin Glass Cleaner"), ("bindi", "Band Aid Strips")])
def test_not_even_when_the_model_gives_the_word_as_it_heard_it(said, here):
    """It was told every name of the shop. When it gives another one, it means another one."""
    open_shop([product(here, price=77), product("Rin Bar"), product("Tata Salt 1kg")])
    heard = {"things": [{"name": said, "qty": 20}]}
    assert Talk()(f"bhai dekho {said} 20 aaye hain", read={"do": "stock_in", **heard})["pending_action"] is None
    assert "77" not in Talk()(f"bhai {said} ka bhav batana", read={"do": "look", "about": "price", **heard})["answer"]


@pytest.fixture
def asked_about():
    """Frooti is not here. There is a fruit jam that sounds a little like it."""
    open_shop([product("Kissan Mixed Fruit Jam 500g", 20, price=77), product("Rin Bar", 2, min_threshold=10), product("Tata Salt 1kg")])
    return Talk()


# Was wrong once. changes.answered and the slot of answers.scope_of know the name and the tap, and no yes: 'Do you mean Kissan Jam?' - 'Haan' - 'Do you mean Kissan Jam?', for ever
@pytest.mark.parametrize("yes", ["haan", "yes", "ji haan", "haan wahi", "हाँ"])
def test_a_yes_to_do_you_mean_this_one_is_a_yes(asked_about, yes):
    asked = asked_about("bhai dekho frooti 20 aaye hain", read={"do": "stock_in", "things": [{"name": "frooti", "qty": 20}]})
    assert options_of(asked) == ["Kissan Mixed Fruit Jam 500g"]
    # Yes, that product. Not yet: add them.
    card = card_of(asked_about(yes, maybe={"do": "yes"}))
    assert (card["product_name"], card["args"]["qty_change"], stock(SHOP, "kissan")) == ("Kissan Mixed Fruit Jam 500g", 20, 20)


# Was wrong once. the same for a question: the slot 'thing:0' of answers.scope_of
def test_and_a_question_gets_its_answer_after_it(asked_about):
    asked_about("bhai frooti ka bhav batana", read={"do": "look", "about": "price", "things": [{"name": "frooti"}]})
    assert "77" in asked_about("haan")["answer"]


# Was wrong once. changes._group and answers._left_out take whatever names.find gives, also a 'maybe': leaving out butter leaves out the batteries, and they are not ordered
def test_what_is_left_out_has_to_be_the_thing_that_was_named():
    open_shop([product("Duracell AA Battery", 1, min_threshold=10), product("Tata Salt 1kg", 1, min_threshold=10)])
    card = card_of(Talk()("butter chhod ke jo kam hai mangwa do", read={"do": "order", "every": "low", "except": ["butter"]}))
    assert {t["name"] for t in card["targets"]} == {"Duracell AA Battery", "Tata Salt 1kg"}


def test_the_same_number_said_shorter_is_another_product():
    """500 is not 50, and "Nail 2 inch" is not the one of three."""
    facts = open_shop([product(n) for n in ("Nail 2 inch", "Nail 3 inch", "Glue 50ml", "Glue 500ml", "Dolo 650", "Dolo 500", "Pan 40", "Pan D")])
    names = names_for(facts)
    for name in ("nail 2 inch", "nail 3 inch", "glue 50ml", "glue 500ml", "dolo 650", "dolo 500", "pan 40", "pan d"):
        found = names.find(name)
        assert (found.status, found.products[0].name.lower()) == ("one", name)
    assert names.find("nail").status == names.find("glue").status == names.find("dolo").status == "several"
    assert names.find("dolo 1000").status != "one"


def test_everybody_finds_what_is_on_their_own_shelf(chemist):
    """Each name whole, in small letters, and without its last word when that still means one thing."""
    facts = fact_store.get(chemist)
    names = names_for(facts)
    for p in facts.products:
        for said in (p.name, p.name.lower(), p.name.upper(), p.barcode, f" {p.name} "):
            assert [f.name for f in names.find(said).products] == [p.name], said
        shorter = names.find(" ".join(p.name.split()[:-1]))
        assert p.name in [f.name for f in shorter.products], p.name


SLIPS = (("v", "w"), ("z", "j"), ("sh", "s"), ("ph", "f"), ("ee", "i"), ("i", "ee"), ("oo", "u"), ("a", "e"), ("e", "a"), ("e", "i"), ("o", "a"), ("ai", "e"), ("th", "t"), ("c", "k"),
         ("k", "c"), ("x", "ks"), ("er", "ar"), ("ll", "l"), ("tt", "t"), ("l", "ll"), ("a", "aa"), ("bh", "b"), ("dh", "d"))
ELSEWHERE = """Tide Plus 1kg|Ariel Matic 1kg|Lifebuoy Soap 100g|Taj Mahal Tea 250g|Nescafe Classic Coffee 50g|Sprite 750ml|Everest Garam Masala 100g|Patanjali Honey 250g|Good Knight Refill
Samsung Galaxy A15|Redmi Note 13 Pro|Realme Narzo 60|Oppo A78|OnePlus Nord CE4|Boat Airdopes 141|Mi Power Bank 10000mAh|Portronics Car Charger|SanDisk Memory Card 64GB|Logitech Keyboard K120
Asian Paints Apex White 20L|Fevicol SH 1kg|Ultratech Cement 50kg|Havells MCB 32A|Anchor Switch 6A|Finolex Wire 1.5mm|Stanley Hammer 16oz|Godrej Lock 7 Lever|Philips Tube Light 20W"""


def test_with_many_products_the_model_is_shown_the_one_that_was_meant():
    """Every name of three shops, slipped once or twice the way accents do. Never another one instead."""
    names = list(dict.fromkeys([p["name"] for p in kirana.PRODUCTS] + [p[1] for p in medical.P] + [n.strip() for ln in ELSEWHERE.split("\n") for n in ln.split("|")]))
    known, luck = names_for(open_shop([product(n) for n in names])), random.Random(7)
    asked = shown = 0
    wrong = []
    for name in names:
        for slips in (1, 1, 2, 2):
            said = " ".join([w for w in name.lower().split() if not w[0].isdigit()][: luck.choice((1, 2, 2))])
            for _ in range(slips):
                a, b = luck.choice([s for s in SLIPS if s[0] in said[1:]] or [("", "")])
                said = said[0] + said[1:].replace(a, b, 1)
            asked += 1
            shown += name in known.near(f"{said} kitna hai")
            found = known.find(said)
            if found.status == "one" and found.products[0].name != name:
                wrong.append((said, name, found.products[0].name))
    assert shown / asked >= 0.94 and not wrong, (shown / asked, wrong)


# Was wrong once. hearing.words keeps only a-z and 0-9 (after Devanagari): a product called பால் or دودھ is 'not in your list'
@pytest.mark.parametrize("name", ["பால்", "పాలు", "દૂધ", "দুধ", "ਦੁੱਧ", "دودھ"])
def test_a_name_in_any_indian_script_is_found(name):
    open_shop([product(name, 7, id="milk"), product("Tea", 3)])
    reply = Talk()(f"{name}?", maybe={"do": "look", "about": "stock", "things": [{"name": name}]})
    assert "7" in words_of(reply) and [i["id"] for i in reply["items"]] == ["milk"]


@pytest.mark.parametrize("name", ["Good Day (75g) – Cashew", "A&B 'Special' | Mix", "100% Juice", "50-50", "No. 1 Soap", "Kitna", "Rate Card", "दूध 1L", "Hide & Seek", "O'Reilly \"Book\"", "a" * 100])
def test_odd_names_are_only_names(name):
    open_shop([product(name, 7, id="odd"), product("Tea", 3)])
    talk = Talk()
    looked = talk(f"how many {name} do i have", maybe={"do": "look", "about": "stock", "things": [{"name": name}]})
    assert "7" in words_of(looked) and [i["id"] for i in looked["items"]] == ["odd"]
    talk(f"add 5 {name}", maybe={"do": "stock_in", "things": [{"name": name, "qty": 5}]})
    talk("haan")
    assert stock(SHOP, name) == 12


# ---------------------------------------------------------------------------
# People
# ---------------------------------------------------------------------------


@pytest.fixture
def people():
    open_shop([product("Tea")], customers=customers("Sharma Traders", "Sharma Medical", "Gupta Store", "Verma Kirana"), invoices=[
        bill(sold("tea", 1, 5000), to="Sharma Traders", paid=0, due=5), bill(sold("tea", 1, 700), to="Sharma Medical", paid=0, due=-3), bill(sold("tea", 1, 90), to="Gupta Store", paid=0, due=2)])
    return Talk()


@pytest.mark.parametrize("said, who, owes", [("gupta", "Gupta Store", "₹90"), ("guptaa ji", "Gupta Store", "₹90"), ("गुप्ता", "Gupta Store", "₹90"), ("sharma medical", "Sharma Medical", "₹700")])
def test_a_customer_is_found_by_a_part_of_the_name(people, said, who, owes):
    reply = people(f"{said} ka udhaar", maybe={"do": "look", "about": "owed", "party": said})
    assert who in words_of(reply) and owes in words_of(reply)


def test_two_sharmas_are_asked_about(people):
    asked = people("sharma ka udhaar", maybe={"do": "look", "about": "owed", "party": "sharma"})
    # What each of them owes says more than "which Sharma?".
    assert all(part in asked["answer"] for part in ("Sharma Traders", "Sharma Medical", "₹700"))
    assert "₹700" in words_of(people("sharma medical ka udhaar"))


def test_money_goes_to_the_sharma_who_was_picked(people):
    people("sharma ne 500 diye", maybe={"do": "payment", "party": "sharma", "amount": 500})
    card = card_of(people("Sharma Medical"))
    assert (card["args"]["customer"], card["args"]["amount"], card["args"]["owed_after"]) == ("Sharma Medical", 500, 200)


@pytest.mark.parametrize("name", ["bhatia", "rohit", "sinha", "mehra", "singh", "iyer"])
def test_a_customer_who_is_not_there_is_not_somebody_else(people, name):
    reply = people(f"{name} ka udhaar kitna hai", maybe={"do": "look", "about": "owed", "party": name})
    assert name.title() in words_of(reply) and "₹" not in reply["answer"]
    assert people(f"{name} ne 50 diye", maybe={"do": "payment", "party": name, "amount": 50})["pending_action"] is None


# Was wrong once. names.one goes by sound, also of the words every shop has in its name: Kiran and Khanna are taken for Verma *Kirana*
@pytest.mark.parametrize("name", ["kiran", "khanna"])
def test_kiran_is_not_verma_kirana(name):
    open_shop([product("Tea")], customers=customers("Verma Kirana", "Gupta Store"), invoices=[bill(sold("tea", 1, 900), to="Verma Kirana", paid=0)])
    assert Talk()(f"{name} ne 500 diye", maybe={"do": "payment", "party": name, "amount": 500})["pending_action"] is None


@pytest.fixture
def two_ramesh():
    open_shop([product("Tea")], customers=[{"id": "r1", "name": "Ramesh", "phone": "9000000001"}, {"id": "r2", "name": "Ramesh", "phone": "9000000002"}], invoices=[
        bill(sold("tea", 1, 700), to="Ramesh", paid=0, customerId="r1"), bill(sold("tea", 1, 300), to="Ramesh", paid=0, customerId="r2")])
    return Talk()


# Was wrong once. answers._owed takes the first of the dues with that name: the other Ramesh's 300 is not mentioned
def test_two_people_of_one_name_both_owe(two_ramesh):
    reply = two_ramesh("ramesh ka udhaar")
    assert "₹1,000" in reply["answer"] or "₹700" in everything(reply) and "₹300" in everything(reply)


# Was wrong once. actions.RecordPayment takes the first with that name: money from one Ramesh is put on the other's bill
def test_money_from_one_of_two_people_of_one_name_is_asked_about(two_ramesh):
    assert two_ramesh("ramesh ne 300 diye")["pending_action"] is None


# Was wrong once. facts.told_apart puts 'Ramesh (0001)' into args['customer'], and the app writes that on the bill (customerName) and into the message: 'Namaste Ramesh (0001),'
@pytest.mark.parametrize("line, form", [("ramesh ka bill banana hai", {"do": "bill", "things": [{"name": "Tea", "qty": 2}]}), ("ramesh ko yaad dilana hai", {"do": "remind"})], ids=["bill", "message"])
def test_what_the_customer_reads_has_their_own_name_on_it(two_ramesh, line, form):
    """The end of the phone number tells the shop which Ramesh. It is no part of his name."""
    card = card_of(two_ramesh(line, read={**form, "party": fact_store.get(SHOP).customer_names[0]}))
    assert card["args"]["customer_id"] and card["args"]["customer"] == "Ramesh"


# Was wrong once. actions.StartBill takes only the name of names.one: with two of them it says 'I can't find a customer called Sharma'
def test_a_bill_for_one_of_two_does_not_say_that_there_is_none():
    open_shop([product("Tea")], customers=customers("Sharma Traders", "Sharma Medical", "Asha"))
    reply = Talk()("sharma ka bill banana hai do chai", read={"do": "bill", "party": "sharma", "things": [{"name": "Tea", "qty": 2}]})
    assert "can't find" not in everything(reply)
