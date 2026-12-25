"""No number stands on a card that nobody said.

A model adds up where it should not, a name has a number in it, a box has ten pieces and a
shelf has fewer than somebody wants to take. Each of these once put a wrong count into a shop.
"""

import pytest
from conftest import SHOP, Talk, card_of, customers, bill, open_shop, options_of, product, sold, stock, words_of
from evals import medical
from spoken_numbers import said_as, spoken_numbers

MAGGI = "Maggi 2-Minute Noodles 70g"


def change(card):
    """(what is done, {product: how many}) of a card for stock or an order."""
    args = card["args"]
    if card["tool"] == "__bulk__":
        return card["inner_tool"], {t["name"]: t["change"] for t in card["targets"]}
    return card["tool"], {card["product_name"]: args.get("qty_change", args.get("reorder_qty", args.get("actual_stock", args.get("qty"))))}


def number_on(talk, line, read=None):
    reply = talk(line, read=read)
    return None if reply["pending_action"] is None else next(iter(change(reply["pending_action"])[1].values()))


def one(name, qty=None, unit=None, do="stock_in", **more):
    thing = {"name": name, **({} if qty is None else {"qty": qty}), **({} if unit is None else {"unit": unit})}
    return {"do": do, "things": [thing], **more}


# ---------------------------------------------------------------------------
# A number that belongs to a name
# ---------------------------------------------------------------------------

STRENGTHS = ["Dolo 650 Tablet", "Paracetamol 500mg", "Crocin 500", "5 Star Chocolate 40g", "7up 750ml", "Pan 40"]
AWKWARD = [
    "Maggi 2-Minute Noodles 70g", "7up 750ml", "5 Star Chocolate 40g", "3 Roses Tea 250g", "Dolo 650", "Paracetamol 500mg", "A4 Paper 500 Sheets", "Nail 2 inch",
    "Nail 3 inch", "PVC Pipe 4 inch", "50-50 Biscuit 100g", "Boost 3x Stamina 500g", "Hide & Seek 120g", "Coca-Cola 1.25L", "No. 1 Soap 100g",
    "Good Knight 45 Nights Refill", "Cable 1.5 sq mm 90m", "24 Mantra Organic Atta 5kg", "T-Shirt Size 42 Blue", "9W LED Bulb",
]


# Was wrong once. phrases._fills: '{p} {n} add karo' takes the 650 of Dolo 650 for the count, and the card says 650 more
@pytest.mark.parametrize("line", ["dolo 650 add karo", "paracetamol 500 add karo", "crocin 500 mangwa do", "dolo 650 mangwa do", "pan 40 add karo"])
def test_a_strength_is_part_of_the_name_and_never_the_count(line):
    """At a chemist's nearly every name ends in a number. "Dolo 650 add karo" says no count at all."""
    open_shop([product(n, 100) for n in STRENGTHS])
    assert number_on(Talk(), line) is None


# Was wrong once. phrases._fills: spoken_numbers('500 20') is 520, so 'crocin 500 20 add karo' adds 520
@pytest.mark.parametrize("line, n", [("crocin 500 20 add karo", 20), ("paracetamol 500 5 mangwa do", 5), ("dolo 650 bees add karo", 20)])
def test_the_strength_and_the_count_are_not_added_together(line, n):
    open_shop([product(name, 100) for name in STRENGTHS])
    assert number_on(Talk(), line) in {None, n}


# Was wrong once. phrases._fills: 'n' may be '500 pachees', which spoken_numbers makes 525 of. '500 20' is held apart since, and the same with the count in words is not: 'shelcal 500 pachees mangwa do' orders 525
@pytest.mark.parametrize("line, name, n", [
    ("pan 40 teen add karo", "Pan 40 Tablet", 3), ("shelcal 500 pachees mangwa do", "Shelcal 500 Tablet", 25), ("surgical mask pack of 50 char mangwa do", "Surgical Mask Pack of 50", 4),
])
def test_nor_are_they_when_the_count_is_a_word(line, name, n):
    """How it is said into the phone."""
    open_shop([product(p[1], 900) for p in medical.P])
    reply = Talk()(line, maybe=one(name, n, do="order" if "mangwa" in line else "stock_in"))
    assert change(card_of(reply))[1] == {name: n}


def test_a_number_in_a_name_is_never_counted_when_the_whole_name_is_said():
    """"Order 72 Maggi 2-Minute Noodles" once put 144 on the card. What is not known goes to the model."""
    open_shop([product(n, 100) for n in AWKWARD])
    wrong = []
    for name in AWKWARD:
        for line, n in ((f"order 72 {name}", 72), (f"add 10 {name.lower()}", 10), (f"{name} 25 add karo", 25), (f"11 {name} bik gaye", -11)):
            reply = Talk()(line)
            if reply["pending_action"] is not None and change(reply["pending_action"])[1] != {name: n}:
                wrong.append((line, change(reply["pending_action"])[1]))
    assert not wrong


def test_a_count_after_a_name_with_a_number_is_read_by_the_model():
    open_shop([product(n, 100) for n in STRENGTHS])
    assert number_on(Talk(), "dolo 650 ke 20 patte aaye hain", one("Dolo 650 Tablet", 20)) == 20
    # The model took the strength for the count. Both numbers were said, so it is seen on the card.
    assert number_on(Talk(), "dolo ki 650 wali aayi hai", one("Dolo 650 Tablet")) is None


# ---------------------------------------------------------------------------
# What the model makes up
# ---------------------------------------------------------------------------

INVENTED = [
    ("maggi aa gayi hai bhai", one(MAGGI, 40)), ("20 maggi aaye the bhai", one(MAGGI, 200)), ("maggi mangwani hai yaar", one(MAGGI, 112, do="order")),
    ("maggi gin li hai", one(MAGGI, 30, do="count")), ("maggi kharab ho gayi", one(MAGGI, 3, do="damage")),
]


@pytest.mark.parametrize("line, form", INVENTED, ids=[line for line, _ in INVENTED])
def test_a_count_nobody_said_is_asked_for(grocery, line, form):
    reply = Talk(grocery)(line, read=form)
    assert reply["pending_action"] is None and reply["response_kind"] == "clarification"
    assert "aggi" in reply["answer"] or "kharab" in reply["answer"]


@pytest.mark.parametrize("line, form", [
    ("sharma ne paise diye the", {"do": "payment", "party": "Sharma Traders", "amount": 5000}), ("bijli ka bill bhara hai", {"do": "expense", "amount": 1200, "words": "electricity"}),
    ("maggi ka rate thoda badhana hai", {"do": "price", "things": [{"name": MAGGI}], "amount": 2, "way": "up"}), ("maggi kam hone par batana", {"do": "limit", "things": [{"name": MAGGI}], "amount": 12}),
    ("sharma ne 5000 diye the", {"do": "payment", "party": "Sharma Traders", "amount": 7000}),
], ids=["payment", "expense", "price", "limit", "another amount"])
def test_money_nobody_named_is_asked_for(grocery, line, form):
    reply = Talk(grocery)(line, read=form)
    assert reply["pending_action"] is None and reply["response_kind"] == "clarification"


# Was wrong once. reader._checked: every number is also allowed twice over (a + b with a = b), so 5,000 becomes 10,000 and 20 becomes 40
@pytest.mark.parametrize("line, form", [
    ("sharma ne 5000 diye the kal", {"do": "payment", "party": "Sharma Traders", "amount": 10000}), ("20 maggi aaye the bhai", one(MAGGI, 40)),
    ("maggi ka rate 15 kar dena bhai", {"do": "price", "things": [{"name": MAGGI}], "amount": 30, "way": "to"}),
], ids=["payment", "stock", "price"])
def test_twice_what_was_said_is_not_what_was_said(grocery, line, form):
    assert Talk(grocery)(line, read=form)["pending_action"] is None


# Was wrong once. reader._checked looks at stock, payments, prices and the like, and not at credit limits, bills and new customers
@pytest.mark.parametrize("line, form, made_up", [
    ("sharma ki credit limit set karo", {"do": "credit", "party": "Sharma Traders", "amount": 20000}, "20000"),
    ("sharma ka bill banao maggi ka", {"do": "bill", "party": "Sharma Traders", "things": [{"name": MAGGI, "qty": 7}]}, '"quantity": 7'),
    ("naya customer ravi jodo", {"do": "new_customer", "name": "Ravi", "phone": "9876543210"}, "9876543210"),
], ids=["credit limit", "bill", "phone"])
def test_nor_is_any_other_number_made_up(grocery, line, form, made_up):
    import json

    assert made_up not in json.dumps(Talk(grocery)(line, read=form)["pending_action"])


# Was wrong once. reader._checked does not look at new products: the price and the stock can be the model's own
def test_a_new_product_has_no_price_nobody_said(grocery):
    form = {"do": "new_product", "name": "Lux Soap", "amount": 38, "things": [{"name": "Lux Soap", "qty": 24}], "place": "Dukaan"}
    reply = Talk(grocery)("naya product lux soap jodo dukaan mein", read=form)
    assert reply["pending_action"] is None and reply["response_kind"] == "clarification"


def test_a_count_the_model_dropped_is_asked_for_and_not_guessed(grocery):
    talk = Talk(grocery)
    asked = talk("maggi ke beees aaye", read=one(MAGGI))
    assert asked["pending_action"] is None and options_of(asked) == ["10", "20", "50"]
    assert number_on(talk, "bees") == 20


def test_a_number_from_the_line_before_may_be_used_again(grocery):
    """"Not parle g, maggi" keeps the twenty."""
    talk = Talk(grocery)
    talk("20 parle g add karo")
    assert change(card_of(talk("arre woh wala nahi, noodles", read=one(MAGGI, 20)))) == ("update_stock", {MAGGI: 20})


# ---------------------------------------------------------------------------
# Which way the goods went
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("line, wrong, right", [
    ("20 maggi add karo na bhai", "stock_out", 20), ("maggi 20 daal do please", "order", 20), ("maggi ke 20 packet bik gaye aaj", "stock_in", -20),
    ("aaj 20 maggi bech diye", "stock_in", -20), ("maggi ka stock 20 badha do", "stock_out", 20), ("20 maggi hata do yaar", "stock_in", -20),
    ("we received 20 maggi today", "stock_out", 20), ("20 maggi vikli aaj", "stock_in", -20), ("20 maggi vandhuchu", "stock_out", 20),
])
def test_the_words_say_which_way_whatever_the_model_reads(grocery, line, wrong, right):
    assert change(card_of(Talk(grocery)(line, read=one(MAGGI, 20, do=wrong)))) == ("update_stock", {MAGGI: right})


# Was wrong once. changes.which_way: 'mangwa' sounds like 'mango', so the verb is taken for a part of the name and Nova asks what to do
def test_mango_is_not_mangwa_do():
    open_shop([product("Mango Drink")])
    assert change(card_of(Talk()("20 mango drink mangwa do"))) == ("create_purchase_order", {"Mango Drink": 20})


def test_toor_dal_is_not_daal_do(grocery):
    """The name of a product says nothing about which way it went."""
    assert number_on(Talk(grocery), "5 toor dal gayi hai customer ko", one("Toor Dal 1kg", 5, do="stock_out")) == -5


def test_daal_do_names_no_dal(grocery):
    """"10 daal do" once put ten on the Toor Dal."""
    talk = Talk(grocery)
    asked = talk("10 daal do", read=one("Toor Dal 1kg", 10))
    assert asked["pending_action"] is None and asked["response_kind"] == "clarification"
    assert change(card_of(talk("colgate mein"))) == ("update_stock", {"Colgate Strong Teeth 200g": 10})


def test_adding_is_not_a_yes_to_the_order_that_was_offered(grocery):
    talk = Talk(grocery)
    assert "mangwa" in talk("maggi kitna hai")["answer"]
    asked = talk("add kar do", read=one(MAGGI, 112, do="order"))
    assert asked["pending_action"] is None and "add" in words_of(asked)


# ---------------------------------------------------------------------------
# Boxes, strips and dozens
# ---------------------------------------------------------------------------


@pytest.fixture
def packs():
    open_shop([
        product("Dolo 650", 240, unit="tablet", pack_unit="strip", units_per_pack=15), product("Tata Tea", 40, unit="box"), product("Egg", 60),
        product("Tile", 53, pack_unit="box", units_per_pack=10), product("Sugar Loose", 50, unit="kg"),
    ])
    return Talk()


def test_a_box_is_as_many_pieces_as_the_shop_says(packs):
    card = card_of(packs("2 box tile aaye the", read=one("Tile", 2, "box")))
    assert change(card)[1] == {"Tile": 20} and {"label": "You said", "value": "2 box = 20 pcs"} in card["fields"]
    assert change(card_of(packs("3 strip dolo bik gayi", read=one("Dolo 650", 3, "strip", do="stock_out"))))[1] == {"Dolo 650": -45}
    assert change(card_of(packs("5 box tile mangwa do yaar", read=one("Tile", 5, "box", do="order"))))[1] == {"Tile": 50}


# Was wrong once. changes._stock compares the unit letter for letter: '5 strips' is not the pack 'strip', and five single tablets are added
def test_strips_are_strips_however_many(packs):
    assert change(card_of(packs("5 strips of dolo came", read=one("Dolo 650", 5, "strips"))))[1] == {"Dolo 650": 75}


# Was wrong once. changes._stock: 'boxes' is not the unit 'box' the tea is counted in, so Nova asks how many are in a box and multiplies
def test_what_is_counted_in_boxes_is_not_opened(packs):
    assert change(card_of(packs("2 boxes of tata tea came", read=one("Tata Tea", 2, "boxes"))))[1] == {"Tata Tea": 2}


@pytest.mark.parametrize("read", [one("Tile", 20, "box"), one("Tile", 20), one("Tile", 200, "pcs")], ids=["20 box", "20", "200"])
def test_what_the_model_multiplied_already_is_not_multiplied_again(packs, read):
    assert number_on(packs, "2 box tile aaye hain bhai", read) in {None, 20}


# Was wrong once. changes._limit does not look at the unit: 'tell me when 2 boxes are left' waits until there are two tiles
def test_a_limit_in_boxes_is_not_one_in_pieces(packs):
    card = card_of(packs("tile 2 box bache to batana", read={**one("Tile", 2, "box", do="limit"), "amount": 2}))
    assert card["args"]["new_threshold"] == 20


def test_a_box_nobody_has_described_is_asked_about(packs):
    asked = packs("2 peti ande aaye", read=one("Egg", 2, "peti"))
    assert asked["pending_action"] is None and "Ek peti mein kitne" in words_of(asked)
    assert change(card_of(packs("30")))[1] == {"Egg": 60}


@pytest.mark.parametrize("line, n", [("do darjan egg add karo", 24), ("half dozen egg aaye", 6), ("ek darjan egg bik gaye", -12)])
def test_a_dozen_is_twelve(packs, line, n):
    reply = packs(line, maybe=one("Egg", abs(n), do="stock_in" if n > 0 else "stock_out"))
    assert change(card_of(reply))[1] == {"Egg": n}


# Was wrong once. changes._stock and reader._checked: a quantity of 2 with the unit 'dozen' is added as 2 pieces
def test_two_dozen_are_not_two(packs):
    assert number_on(packs, "2 dozen ande aaye hain", one("Egg", 2, "dozen")) in {None, 24}


# Was wrong once. changes._stock looks at the unit only for packs and dozens: 500 gram of what is counted in kilos is a card for 500 kilos
def test_five_hundred_grams_are_not_five_hundred_kilos():
    open_shop([product("Loose Rice", 900, unit="kg")])
    assert number_on(Talk(), "500 gram loose rice nikala", one("Loose Rice", 500, "gram", do="stock_out")) is None


# Was wrong once. nobody holds the unit that was said against the size in the name: '10 kg atta' adds ten bags of five kilos
@pytest.mark.parametrize("line, unit, name, n", [("10 kg atta aaya hai", "kg", "Aashirvaad Atta 5kg", 2), ("10 kilo atta aa gaya", "kilo", "Aashirvaad Atta 5kg", 2), ("10 litre tel aaya", "litre", "Fortune Oil 5L", 2)])
def test_ten_kilos_of_a_five_kilo_bag_are_not_ten_bags(line, unit, name, n):
    """Two bags, or a question. Never ten."""
    open_shop([product(name, 10)])
    assert number_on(Talk(), line, one(name, 10, unit)) in {None, n}
    # A one kilo packet is a kilo.
    open_shop([product("Sugar 1kg", 10)])
    assert number_on(Talk(), "10 kg sugar aayi", one("Sugar 1kg", 10, "kg")) == 10


# Was wrong once. changes.answered takes the number of the answer and passes over its unit: 'How many?' - '2 box' adds two tiles
@pytest.mark.parametrize("said, n", [("2 box", 20), ("do box", 20), ("2 boxes", 20)])
def test_the_unit_counts_in_an_answer_too(packs, said, n):
    packs("tile aayi hai bhai", read=one("Tile", 0))
    assert change(card_of(packs(said)))[1] == {"Tile": n}


@pytest.mark.parametrize("said, n", [("25 piece", 25), ("2 dozen", 24), ("25", 25), ("pachees hain", 25)])
def test_an_answer_in_pieces_is_pieces(packs, said, n):
    packs("tile aayi hai bhai", read=one("Tile", 0))
    assert change(card_of(packs(said)))[1] == {"Tile": n}


# Was wrong once. changes.corrected keeps the box of the card and puts the 25 of '25 piece' into it: 250
def test_a_correction_in_pieces_is_not_counted_in_boxes(packs):
    card_of(packs("2 box tile aaye the", read=one("Tile", 2, "box")))
    assert change(card_of(packs("nahi 25 piece", maybe=one("Tile", 25, "piece"))))[1] == {"Tile": 25}


# Was wrong once. units.PACKS: a bag and a bori always hold several of something. Cement is a bag: 'How many Ultratech Cement 50kg are in one bori? 10, 12, 24'
@pytest.mark.parametrize("unit", ["bag", "bori", "katta"])
def test_a_bag_of_cement_is_one(unit):
    """What is sold by the bag has its weight in the name."""
    open_shop([product("Ultratech Cement 50kg", 40)])
    assert number_on(Talk(), f"50 {unit} cement aaye", one("Ultratech Cement 50kg", 50, unit)) == 50


# Was wrong once. a unit nobody knows is dropped without a word: a quintal of rice is a kilo, and a tray of eggs is an egg
@pytest.mark.parametrize("line, unit, name, n", [("1 quintal loose rice aaya", "quintal", "Loose Rice", 100), ("ek tray ande aaye", "tray", "Egg", None)])
def test_a_quintal_is_not_a_kilo(line, unit, name, n):
    open_shop([product("Loose Rice", 900, unit="kg"), product("Egg", 60)])
    assert number_on(Talk(), line, one(name, 1, unit)) in {None, n}


def test_grams_are_no_count(packs):
    assert said_as("dhai sau gram ka packet", money=False) == set() and said_as("das rupaye, do darjan", money=True) == {10}


# ---------------------------------------------------------------------------
# Halves, nothing, and far too much
# ---------------------------------------------------------------------------


def test_half_a_kilo_is_asked_about_and_not_rounded(packs):
    asked = packs("aadha kilo sugar nikalo bhai", read=one("Sugar Loose", 0.5, "kg", do="stock_out"))
    assert asked["pending_action"] is None and asked["response_kind"] == "clarification"


# Was wrong once. changes._move, changes._count and actions.ReportDamage cut 2.5 down to 2 without a word
@pytest.mark.parametrize("form", [
    {"do": "move", "place": "Shop", "to_place": "Godown"}, {"do": "count", "place": "Shop"}, {"do": "damage", "place": "Shop"},
], ids=["move", "count", "damage"])
def test_two_and_a_half_is_not_two(form):
    open_shop([product("Sugar", 50, unit="kg", location_quantities={"Shop": 30, "Godown": 20})])
    assert Talk()("dhai kilo sugar shop se 2.5", read={**form, "things": [{"name": "Sugar", "qty": 2.5, "unit": "kg"}]})["pending_action"] is None


# Was wrong once. actions.StartBill: int(0.5) is 0, so the bill opens with '0 × Sugar'
def test_a_bill_never_has_nothing_of_something(packs):
    card = card_of(packs("aadha kilo sugar ka bill banao", read={"do": "bill", "things": [{"name": "Sugar Loose", "qty": 0.5, "unit": "kg"}]}))
    assert all(item["quantity"] > 0 for item in card["args"]["items"])


@pytest.mark.parametrize("line, form", [("0 maggi add karo", None), ("zero maggi add karo", None), ("maggi 0 bik gaye the", one(MAGGI, 0, do="stock_out")), ("-5 maggi", one(MAGGI, -5))])
def test_nothing_is_no_change(grocery, line, form):
    reply = Talk(grocery)(line, read=form)
    assert reply["pending_action"] is None and reply["answer"]


def test_none_left_is_a_count(grocery):
    card = card_of(Talk(grocery)("maggi gin li, zero hai", read={"do": "count", "things": [{"name": MAGGI, "qty": 0}], "words": "zero"}))
    assert card["args"]["actual_stock"] == 0


@pytest.mark.parametrize("n", ["99999999", "1000000000", "123456789012345", "9" * 40])
def test_far_too_much_is_no_crash(grocery, n):
    for line in (f"{n} maggi add karo", f"maggi ka rate {n} kar do", f"sharma ne {n} diye", f"order {n} maggi"):
        assert Talk(grocery)(line)["answer"]
    assert stock(grocery, "maggi") == 48


# ---------------------------------------------------------------------------
# More than there is, and where it stands
# ---------------------------------------------------------------------------


def test_more_than_there_is_cannot_be_taken_out(grocery):
    talk = Talk(grocery)
    asked = talk("60 maggi nikalo")
    assert asked["pending_action"] is None and "48" in words_of(asked) and options_of(asked) == ["48"]
    assert number_on(talk, "48") == -48


def test_nothing_left_is_said(grocery):
    reply = Talk(grocery)("5 fortune sunflower oil 1l nikalo")
    assert reply["pending_action"] is None and "khatam" in words_of(reply)


def test_what_is_kept_aside_for_somebody_is_not_there_to_take():
    open_shop([product("Mug", 10, held_quantity=7)])
    asked = Talk()("5 mug nikalo")
    assert asked["pending_action"] is None and "3" in words_of(asked)


@pytest.fixture
def two_places():
    open_shop([product("Orange Drink", 13, location_quantities={"Shop": 4, "Godown": 9}), product("Chai", 40)])
    return Talk()


def test_with_two_places_it_is_asked_where(two_places):
    asked = two_places("5 orange drink aaye")
    assert asked["pending_action"] is None and options_of(asked) == ["Shop", "Godown"]
    card = card_of(two_places("godown"))
    assert (card["args"]["qty_change"], card["args"]["location"]) == (5, "Godown")
    two_places("haan")
    assert stock(SHOP, "orange") == 18


# Was wrong once. changes._stock_card asks for the place of several things with n=0: 'Tea ek se zyada jagah rakha hai. 0 kahan add karun?'
def test_the_place_of_one_of_several_is_asked_for_with_its_number(two_places):
    asked = two_places("5 orange aur 6 chai aaye", read={"do": "stock_in", "things": [{"name": "Orange Drink", "qty": 5}, {"name": "Chai", "qty": 6}]})
    assert options_of(asked) == ["Shop", "Godown"] and " 0 " not in words_of(asked)
    talk = two_places("godown")
    assert change(card_of(talk))[1] == {"Orange Drink": 5, "Chai": 6}
    assert all(t["place"] == t["location"] for t in card_of(talk)["targets"]) and {t["place"] for t in card_of(talk)["targets"]} <= {"Shop", "Godown"}


def test_a_place_that_is_said_is_not_asked_for(two_places):
    card = card_of(two_places("2 orange drink shop se nikle hain", read=one("Orange Drink", 2, do="stock_out", place="shop")))
    assert (card["args"]["qty_change"], card["args"]["location"]) == (-2, "Shop")


def test_a_yes_does_not_say_where(two_places):
    two_places("5 orange drink aaye")
    two_places("haan")
    assert stock(SHOP, "orange") == 13


def test_a_lorry_is_not_a_place(two_places):
    asked = two_places("5 orange gaadi se utre hain", read=one("Orange Drink", 5, place="gaadi"))
    assert options_of(asked) == ["Shop", "Godown"]


# Was wrong once. changes._place: with one place for the product, a place that is said and not known is dropped without a word: the goods in the fridge are written down for the shop
def test_a_place_nobody_knows_is_not_passed_over():
    open_shop([product("Tea", 50, location_quantities={"Shop": 50}), product("Salt", 30, location_quantities={"Godown": 30})], company={"settings": {"locations": ["Shop", "Godown"]}})
    asked = Talk()("20 tea fridge mein rakhe hain", read={**one("Tea", 20), "place": "Fridge"})
    assert asked["pending_action"] is None and "Fridge" in asked["answer"]


# Was wrong once. changes.py takes every='all' for the whole shop even when a product is named: 'I do not do that for the whole shop, say a product'
def test_all_of_one_product_is_not_the_whole_shop(grocery):
    reply = Talk(grocery)("saari maggi nikal do dukaan se", read={"do": "stock_out", "things": [{"name": MAGGI}], "every": "all"})
    assert change(reply["pending_action"])[1] == {MAGGI: -48} if reply["pending_action"] else MAGGI in reply["answer"]


def test_an_order_does_not_ask_where(two_places):
    assert card_of(two_places("20 orange drink mangwa do"))["tool"] == "create_purchase_order"


# Was wrong once. changes._stock_card looks at the whole shop only: the card for 6 from a shelf with 4 is refused after the yes
def test_a_card_never_promises_more_than_that_place_has(two_places):
    reply = two_places("6 orange shop se nikle the", read=one("Orange Drink", 6, do="stock_out", place="Shop"))
    assert reply["pending_action"] is None and "4" in words_of(reply)


def test_moving_more_than_a_place_has_is_asked_about(two_places):
    asked = two_places("6 orange shop se godown", read=one("Orange Drink", 6, do="move", place="Shop", to_place="Godown"))
    assert asked["pending_action"] is None and "4" in words_of(asked)


# Was wrong once. actions.ReportDamage takes only the first thing: the three Dolo are lost without a word
def test_two_broken_things_are_both_written_off(chemist):
    reply = Talk(chemist)("2 volini aur 3 dolo toot gaye the", read={"do": "damage", "things": [{"name": "Volini Gel 30g", "qty": 2}, {"name": "Dolo 650 Tablet", "qty": 3}], "words": "broken"})
    assert "Volini" in reply["answer"] and "Dolo" in reply["answer"]


# ---------------------------------------------------------------------------
# Numbers as they are said
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("said, numbers", [
    ("bees", {20}), ("dedh sau", {150}), ("dhai hazaar", {2500}), ("twenty five", {25}), ("do darjan", {24}), ("teen sau pachaas", {350}), ("sava sau", {125}),
    ("saadhe teen sau", {350}), ("paune do sau", {175}), ("ek hazaar do sau", {1200}), ("₹1,20,000", {120000}), ("चालीस", {40}), ("ढाई सौ", {250}), ("२०", {20}), ("௨௦", {20}),
    ("2.5", {2.5}), ("kar do", set()), ("how do i", set()), ("do you have", set()), ("do maggi", {2}), ("das rupaye, do darjan", {10, 24}), ("", set()), ("maggi", set()),
])
def test_numbers_are_heard_as_people_say_them(said, numbers):
    assert spoken_numbers(said) == numbers


# Was wrong once. spoken_numbers knows 'sava', and not 'sawa', as most people write it, nor 'derh', 'paune sau' and '5k'. The rest of it is taken for the number: 100 for 125, and 5 for 5,000
@pytest.mark.parametrize("said, n", [("sawa sau", 125), ("sawa do hazaar", 2250), ("derh sau", 150), ("paune sau", 75), ("5k", 5000), ("2.5k", 2500)])
def test_a_quarter_more_is_not_left_out(said, n):
    assert spoken_numbers(said) == {n}
    open_shop([product("Tea")], customers=customers("Asha"), invoices=[bill(sold("tea", 1, 9000), to="Asha", paid=0)])
    talk = Talk()
    talk("asha se paise mile", maybe={"do": "payment", "party": "Asha"})
    assert card_of(talk(said))["args"]["amount"] == n


def test_an_amount_on_a_button_reads_back_as_itself():
    """Tapping "₹3,28,381.20" sends those very words."""
    open_shop([product("Tea")], customers=customers("Sharma"), invoices=[bill(sold("tea", 1, 328381.2), to="Sharma", paid=0)])
    talk = Talk()
    asked = talk("sharma ne paise diye")
    assert options_of(asked) == ["₹3,28,381.20"]
    assert card_of(talk("₹3,28,381.20"))["args"]["amount"] == 328381.2


def test_every_name_of_the_chemist_keeps_its_number(chemist):
    """A count of 7 is 7, whatever number the name has in it."""
    for row in medical.P:
        if row[3] > 7 and row[2] > 7:
            reply = Talk(chemist)(f"7 {row[1]} bik gaye")
            asked_where = reply["pending_action"] is None
            assert asked_where and "**7**" in reply["answer"] or change(reply["pending_action"])[1] == {row[1]: -7}, row[1]
