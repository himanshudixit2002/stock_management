"""A neighbourhood kirana shop, and how the person behind the counter talks.

The other suites check that Nova answers a clearly written question correctly.
This one checks that it understands people: accents the recogniser spells its
own way, Hindi numbers, half a sentence now and the rest a moment later, a name
that is nearly right. Every case is a short conversation, graded on what Nova
ends up doing rather than on its wording.

``CASES`` is what the understanding layer was developed against. ``HELD_OUT``
was written at the same time, by the same hand, and is only for finding out
whether that work generalises. Do not tune to it: when one fails, work out what
kind of thing it is, add new examples of that kind to ``CASES``, and fix those.
"""

from __future__ import annotations

from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, NamedTuple, Tuple

COMPANY = "kirana_eval"


def _day(days: int) -> str:
    return (datetime.now(timezone.utc) + timedelta(days=days)).isoformat()


def _p(pid, name, stock, minimum, category, cost, price, shelf="Dukaan", shelves=None):
    row = {
        "id": f"k_{pid}", "barcode": f"BC{pid.upper()}",
        "name": name, "stock": stock, "min_threshold": minimum, "category": category,
        "cost_price": cost, "selling_price": price, "location": shelf,
    }
    if shelves:
        row["location_quantities"] = shelves
    return row


PRODUCTS: List[Dict[str, Any]] = [
    _p("maggi", "Maggi 2-Minute Noodles 70g", 48, 60, "Snacks", 11, 14),
    _p("parle", "Parle-G Biscuit 800g", 30, 20, "Biscuits", 72, 85),
    _p("goodday", "Britannia Good Day Cashew", 25, 15, "Biscuits", 25, 30),
    _p("atta", "Aashirvaad Atta 5kg", 8, 12, "Staples", 210, 245),
    _p("rice", "India Gate Basmati Rice 5kg", 14, 10, "Staples", 480, 560),
    _p("toor", "Toor Dal 1kg", 22, 15, "Staples", 130, 155),
    _p("sugar", "Sugar 1kg", 60, 25, "Staples", 40, 46),
    _p("salt", "Tata Salt 1kg", 75, 30, "Staples", 22, 28),
    _p("oil", "Fortune Sunflower Oil 1L", 0, 18, "Oils", 125, 145),
    _p("ghee", "Amul Ghee 500ml", 9, 6, "Dairy", 290, 330),
    _p("milk", "Amul Milk 1L", 6, 20, "Dairy", 60, 66),
    _p("butter", "Amul Butter 500g", 11, 10, "Dairy", 250, 285),
    _p("curd", "Mother Dairy Curd 400g", 16, 10, "Dairy", 30, 35),
    _p("tea", "Red Label Tea 500g", 19, 10, "Beverages", 230, 265),
    _p("thums", "Thums Up 750ml", 36, 24, "Beverages", 32, 40),
    _p("bisleri", "Bisleri Water 1L", 90, 40, "Beverages", 14, 20),
    _p("surf", "Surf Excel Detergent 1kg", 13, 10, "Household", 120, 140),
    _p("vim", "Vim Bar 200g", 40, 20, "Household", 15, 20),
    _p("colgate", "Colgate Strong Teeth 200g", 18, 12, "Personal Care", 95, 110),
    _p("dettol", "Dettol Soap 125g", 27, 15, "Personal Care", 38, 45),
    _p("clinic", "Clinic Plus Shampoo 175ml", 7, 8, "Personal Care", 88, 105),
    _p("lays", "Lays Magic Masala", 3, 25, "Snacks", 16, 20),
    _p("kurkure", "Kurkure Masala Munch", 44, 25, "Snacks", 16, 20),
    _p("bhujia", "Haldiram Aloo Bhujia 200g", 21, 12, "Snacks", 48, 55),
    _p("incense", "Cycle Agarbatti", 33, 10, "Pooja", 20, 30, shelves={"Dukaan": 13, "Godown": 20}),
]

TRANSACTIONS = [
    {"id": f"t{i}", "productId": f"k_{pid}", "type": "stock_out", "quantity": n, "date": _day(-d)}
    for i, (pid, n, d) in enumerate([
        ("maggi", 40, 3), ("maggi", 35, 12), ("milk", 60, 1), ("milk", 55, 8), ("parle", 18, 5), ("lays", 30, 4),
        ("oil", 22, 6), ("sugar", 25, 9), ("atta", 9, 7), ("thums", 20, 2), ("bisleri", 45, 2), ("salt", 12, 10),
        ("surf", 6, 14), ("tea", 8, 11), ("curd", 14, 3), ("kurkure", 26, 5), ("butter", 5, 6),
    ])
]

CUSTOMERS = [
    {"id": "c_sharma", "name": "Sharma Traders", "phone": "9876500001"},
    {"id": "c_gupta", "name": "Gupta General Store", "phone": "9876500002"},
    {"id": "c_verma", "name": "Verma Kirana", "phone": "9876500003"},
]


def _inv(iid, customer_id, name, total, paid, due):
    return {
        "id": iid, "invoiceNumber": iid.upper(), "invoiceType": "sales", "status": "sent", "customerId": customer_id,
        "customerName": name, "grandTotal": total, "amountPaid": paid, "dueDate": _day(due), "invoiceDate": _day(due - 15),
        "items": [],
    }


INVOICES = [
    _inv("inv-201", "c_sharma", "Sharma Traders", 12500, 0, -14),
    _inv("inv-202", "c_gupta", "Gupta General Store", 4200, 0, -5),
    _inv("inv-203", "c_verma", "Verma Kirana", 900, 0, 10),
]


# ---------------------------------------------------------------------------
# What counts as understood
# ---------------------------------------------------------------------------

class Case(NamedTuple):
    group: str
    turns: Tuple[Any, ...]        # a string, or a list of what the recogniser was torn between
    want: Dict[str, Any]          # see ``evals/judge.py``


def add(product, n):
    return {"change": {product: n}}


def order(product, n):
    return {"order": {product: n}}


def asks(*needles):
    return {"asks": True, "has": needles}


def says(*needles):
    return {"has": needles}


C = Case

CASES: List[Case] = [
    # -- names the recogniser spells its own way -----------------------------
    C("accent", ("how much maigi is there",), says("Maggi", "48")),
    C("accent", ("meggie kitna hai",), says("Maggi", "48")),
    C("accent", ("parlay ji ka stock batao",), says("Parle-G", "30")),
    C("accent", ("parle ji kitne hai",), says("Parle-G", "30")),
    C("accent", ("ashirwad aata kitna bacha hai",), says("Aashirvaad", "8")),
    C("accent", ("self excel ka price",), says("Surf Excel", "140")),
    C("accent", ("surf axel kitna hai",), says("Surf Excel", "13")),
    C("accent", ("dettle soap stock",), says("Dettol", "27")),
    C("accent", ("call gate kitna hai",), says("Colgate", "18")),
    C("accent", ("kur kure ka stock",), says("Kurkure", "44")),
    C("accent", ("tour dal ka rate kya hai",), says("Toor Dal", "155")),
    C("accent", ("thumbs up kitni bottle hai",), says("Thums Up", "36")),
    C("accent", ("bisleri vater kitna hai",), says("Bisleri", "90")),
    C("accent", ("amool butter kitna hai",), says("Amul Butter", "11")),
    C("accent", ("haldi ram bhujiya kitna hai",), says("Haldiram", "21")),
    C("accent", ("wim bar stock",), says("Vim Bar", "40")),
    C("accent", ("red lebal tea kitna hai",), says("Red Label", "19")),
    C("accent", ("clinik plus shampu kitna hai",), says("Clinic Plus", "7")),
    # -- everyday Hindi names for things on the shelf ------------------------
    C("hindi_name", ("cheeni kitni hai",), says("Sugar", "60")),
    C("hindi_name", ("namak kitna bacha hai",), says("Tata Salt", "75")),
    C("hindi_name", ("doodh kitna hai",), says("Amul Milk", "6")),
    C("hindi_name", ("chawal ka rate batao",), says("Basmati", "560")),
    C("hindi_name", ("makhan ka stock",), says("Amul Butter", "11")),
    C("hindi_name", ("dahi kitna hai",), says("Curd", "16")),
    C("hindi_name", ("tel khatam ho gaya kya",), says("Fortune")),
    C("hindi_name", ("chai patti kitni hai",), says("Red Label", "19")),
    # -- the shop's own words, misheard ---------------------------------------
    C("misheard", ("what is running loo",), says("Fortune", "Lays")),
    C("misheard", ("lo stock dikhao",), says("Fortune", "Amul Milk")),
    C("misheard", ("low stalk batao",), says("Fortune", "Amul Milk")),
    C("misheard", ("who owns me money",), says("Sharma")),
    C("misheard", ("kis ka paisa baaki he",), says("Sharma")),
    C("misheard", ("best saler kya hai",), says("Amul Milk")),
    # -- Hindi script, which the Hindi recogniser returns --------------------
    C("devanagari", ("मैगी कितना है",), says("Maggi", "48")),
    C("devanagari", ("चीनी कितनी है",), says("Sugar", "60")),
    C("devanagari", ("बीस मैगी ऐड करो",), add("maggi", 20)),
    C("devanagari", ("लो स्टॉक दिखाओ",), says("Fortune")),
    C("devanagari", ("किसका पैसा बाकी है",), says("Sharma")),
    C("devanagari", ("पारले जी दस पैकेट निकालो",), add("parle", -10)),
    C("devanagari", ("क्या मंगवाना है",), says("Fortune")),
    # -- numbers the way they are said ----------------------------------------
    C("numbers", ("add twenty maggi",), add("maggi", 20)),
    C("numbers", ("bees maggi add karo",), add("maggi", 20)),
    C("numbers", ("pachaas parle g add kar do",), add("parle", 50)),
    C("numbers", ("add one hundred bisleri",), add("bisleri", 100)),
    C("numbers", ("do darjan thums up add karo",), add("thums", 24)),
    C("numbers", ("dedh sau maggi order karo",), order("maggi", 150)),
    C("numbers", ("add twenty five vim bar",), add("vim", 25)),
    C("numbers", ("paanch surf excel nikalo",), add("surf", -5)),
    C("numbers", ("half dozen dettol add karo",), add("dettol", 6)),
    # -- any way of saying it --------------------------------------------------
    C("verbs", ("maggi mein 20 daal do",), add("maggi", 20)),
    C("verbs", ("20 maggi aa gaya",), add("maggi", 20)),
    C("verbs", ("20 maggi aaya hai",), add("maggi", 20)),
    C("verbs", ("maggi 20 packet jod do",), add("maggi", 20)),
    C("verbs", ("maggi ka stock 20 badha do",), add("maggi", 20)),
    C("verbs", ("put 20 maggi in stock",), add("maggi", 20)),
    C("verbs", ("got 20 maggi today",), add("maggi", 20)),
    C("verbs", ("5 vim bar bik gaye",), add("vim", -5)),
    C("verbs", ("i sold 5 vim bar",), add("vim", -5)),
    C("verbs", ("vim bar 5 kam kar do",), add("vim", -5)),
    C("verbs", ("5 vim bar becha",), add("vim", -5)),
    C("verbs", ("take out 5 vim bar",), add("vim", -5)),
    C("verbs", ("maggi 50 mangwa do",), order("maggi", 50)),
    C("verbs", ("50 maggi manga lo",), order("maggi", 50)),
    C("verbs", ("i want to buy 50 maggi",), order("maggi", 50)),
    C("verbs", ("add maigi twenty",), add("maggi", 20)),
    C("verbs", ("maggi plus 20",), add("maggi", 20)),
    # -- one thing missing: ask for that, then finish the job -----------------
    C("missing", ("add maggi",), asks("Maggi")),
    C("missing", ("add maggi", "20"), add("maggi", 20)),
    C("missing", ("add maggi", "twenty packets"), add("maggi", 20)),
    C("missing", ("maggi add karo", "bees"), add("maggi", 20)),
    C("missing", ("maggi add karna hai", "bees kar do"), add("maggi", 20)),
    C("missing", ("add 20",), asks()),
    C("missing", ("add 20", "maggi"), add("maggi", 20)),
    C("missing", ("20 add karo", "maigi mein"), add("maggi", 20)),
    C("missing", ("stock add karo", "maggi", "bees"), add("maggi", 20)),
    C("missing", ("stock add karna hai", "20 maggi"), add("maggi", 20)),
    C("missing", ("order maggi", "50"), order("maggi", 50)),
    C("missing", ("kuch order karna hai", "maggi 50"), order("maggi", 50)),
    # -- changing your mind ------------------------------------------------------
    C("change_mind", ("add 20 maggi", "nahi 30"), add("maggi", 30)),
    C("change_mind", ("add 20 maggi", "tees kar do"), add("maggi", 30)),
    C("change_mind", ("add 20 maggi", "no make it thirty"), add("maggi", 30)),
    C("change_mind", ("add 20 maggi", "20 nahi 30"), add("maggi", 30)),
    C("change_mind", ("add 20 maggi", "maggi nahi parle g"), add("parle", 20)),
    C("change_mind", ("add 20 maggi", "no parle g"), add("parle", 20)),
    C("change_mind", ("add 20 maggi", "add nahi nikalna hai"), add("maggi", -20)),
    # -- yes and no, as people say them ----------------------------------------
    C("yes_no", ("add 20 maggi", "haan ji"), {"done": {"maggi": 20}}),
    C("yes_no", ("add 20 maggi", "ha kar do"), {"done": {"maggi": 20}}),
    C("yes_no", ("add 20 maggi", "bilkul"), {"done": {"maggi": 20}}),
    C("yes_no", ("add 20 maggi", "theek hai kar do"), {"done": {"maggi": 20}}),
    C("yes_no", ("add 20 maggi", "done"), {"done": {"maggi": 20}}),
    C("yes_no", ("add 20 maggi", "yes yes"), {"done": {"maggi": 20}}),
    C("yes_no", ("add 20 maggi", "हाँ कर दो"), {"done": {"maggi": 20}}),
    C("yes_no", ("add 20 maggi", "nahi rehne do"), {"done": {}}),
    C("yes_no", ("add 20 maggi", "nahi chahiye"), {"done": {}}),
    C("yes_no", ("add 20 maggi", "arre nahi"), {"done": {}}),
    # -- which one? --------------------------------------------------------------
    C("which", ("add 10 amul",), asks("Amul")),
    C("which", ("add 10 amul", "butter wala"), add("butter", 10)),
    C("which", ("add 10 amul", "the milk one"), add("milk", 10)),
    C("which", ("add 10 amul", "doodh"), add("milk", 10)),
    C("which", ("add 10 amul", "pehla wala"), {"picked": 0}),
    C("which", ("add 10 amul", "second one"), {"picked": 1}),
    C("which", ("add 10 agarbatti", "godown mein"), {"change": {"incense": 10}, "at": "Godown"}),
    C("which", ("add 10 agarbatti", "dukan"), {"change": {"incense": 10}, "at": "Dukaan"}),
    C("which", ("godown mein 10 agarbati daal do",), {"change": {"incense": 10}, "at": "Godown"}),
    # -- several things in one breath -------------------------------------------
    C("many", ("add 20 maggi and 10 parle g",), {"change": {"maggi": 20, "parle": 10}}),
    C("many", ("20 maggi aur 10 surf excel add karo",), {"change": {"maggi": 20, "surf": 10}}),
    C("many", ("5 vim bar 3 dettol aur 2 colgate bik gaye",), {"change": {"vim": -5, "dettol": -3, "colgate": -2}}),
    C("many", ("add 20 maggi and 10 parle g", "haan"), {"done": {"maggi": 20, "parle": 10}}),
    # -- following on ---------------------------------------------------------------
    C("follow", ("maggi kitna hai", "aur parle g"), says("Parle-G", "30")),
    C("follow", ("maggi kitna hai", "iska price"), says("14")),
    C("follow", ("maggi kitna hai", "20 aur daal do"), add("maggi", 20)),
    C("follow", ("maggi kitna hai", "add 20 more"), add("maggi", 20)),
    C("follow", ("doodh kitna hai", "50 mangwa do"), order("milk", 50)),
    C("follow", ("maggi kitna hai", "rate kya hai"), says("Maggi", "14")),
    # -- the recogniser was unsure -----------------------------------------------
    C("alternatives", (["add 20 maggie not", "add 20 maggi noodles"],), add("maggi", 20)),
    C("alternatives", (["who's me money", "who owes me money"],), says("Sharma")),
    C("alternatives", (["ad to any mag", "add 20 maggi", "at 20 maggi"],), add("maggi", 20)),
    # -- loose questions -----------------------------------------------------------
    C("questions", ("aaj kya mangwana padega",), says("Fortune")),
    C("questions", ("kaun sa maal khatam hone wala hai",), says("Amul Milk")),
    C("questions", ("kya kya khatam hai",), says("Fortune")),
    C("questions", ("konsa saman kam hai",), says("Amul Milk")),
    C("questions", ("sabse zyada kya bikta hai",), says("Amul Milk")),
    C("questions", ("sabse jyada bikne wala maal",), says("Amul Milk")),
    C("questions", ("kaunsa maal nahi bik raha",), says("Agarbatti")),
    C("questions", ("mera total stock kitne ka hai",), says("47,")),
    C("questions", ("dukan mein kitna maal hai",), says("25")),
    C("questions", ("maggi hai kya",), says("Maggi", "48")),
    C("questions", ("tel hai kya",), says("Fortune")),
    C("questions", ("do we have dettol",), says("Dettol", "27")),
    C("questions", ("milk khatam hone wala hai kya",), says("Amul Milk", "6")),
    C("questions", ("maggi kitne din chalegi",), says("Maggi")),
    C("questions", ("maggi kitna bika",), says("Maggi", "75")),
    C("questions", ("biscuit kitne hai",), says("Parle-G")),
    C("questions", ("snacks mein kya kya hai",), says("Maggi", "Kurkure")),
    C("questions", ("snacks mein kya khatam ho raha hai",), says("Lays")),
    C("questions", ("household mein kya kam hai",), says()),
    C("questions", ("mere paas surf hai kya",), says("Surf Excel", "13")),
    C("questions", ("aur kya mangwana chahiye boss",), says("Fortune")),
    C("questions", ("kaunsi item khatam hui",), says("Fortune")),
    C("questions", ("curd kitne din aur chalega",), says("Curd")),
    C("questions", ("hello",), says("Nova")),
    C("questions", ("kaise ho",), says("Nova")),
    C("questions", ("tum kya kar sakti ho",), says("Nova")),
    # -- people, by sound ------------------------------------------------------------
    C("people", ("sarma ka kitna baaki hai",), says("Sharma", "12,500")),
    C("people", ("sharma ji ka udhaar kitna hai",), says("Sharma", "12,500")),
    C("people", ("gupta ji ne kitna dena hai",), says("Gupta", "4,200")),
    C("people", ("varma ka udhar",), says("Verma", "900")),
    C("people", ("sharma ka khata dikhao",), says("Sharma", "12,500")),
    C("people", ("verma se kitna lena hai",), says("Verma", "900")),
    C("people", ("guptaa ko message bhejo payment ke liye",), {"tool": "remind_customer"}),
    C("people", ("sharma ko yaad dila do",), {"tool": "remind_customer"}),
    C("people", ("sarma ne 5000 diye",), {"tool": "record_payment", "has": ("5,000",)}),
    C("people", ("sharma paid five thousand by gpay",), {"tool": "record_payment", "has": ("5,000",)}),
    C("people", ("gupta ka paanch sau jama karo",), {"tool": "record_payment", "has": ("500",)}),
    C("people", ("payment aaya hai", "gupta", "do hazaar"), {"tool": "record_payment", "has": ("2,000",)}),
    # -- prices and expenses -------------------------------------------------------------
    C("money", ("maggi ka rate 15 kar do",), {"tool": "change_price", "has": ("Maggi", "15")}),
    C("money", ("maigi ka daam pandrah kar do",), {"tool": "change_price", "has": ("Maggi", "15")}),
    C("money", ("bijli ka bill do hazaar diya",), {"tool": "add_expense", "has": ("2,000",)}),
    C("money", ("chai pe 50 rupaye kharch hue",), {"tool": "add_expense", "has": ("50",)}),
    # -- never a wrong guess ------------------------------------------------------
    C("safe", ("maggi kitna hai", "low stock in snacks"), {"no_card": True}),
    C("safe", ("maggi kitna hai", "put it differently"), {"no_card": True}),
    C("safe", ("maggi kitna hai", "stock add karo"), {"no_card": True}),
    C("safe", ("maggi kitna hai", "got it"), {"no_card": True}),
    C("safe", ("maggi kitna hai", "what came in today"), {"no_card": True}),
    C("safe", ("maggi kitna hai", "less than 20 left kya kya hai"), {"no_card": True}),
    C("safe", ("add 20 maggi", "tell me about parle g"), {"done": {}}),
    C("safe", ("add 20 maggi", "ok but how much is parle g"), {"done": {}}),
    C("safe", ("add 20 maggi", "haan lekin price kya hai"), {"done": {}}),
    C("safe", ("add 20 maggi", "tees kar do"), {"done": {}}),
    C("safe", ("add 20 maggi", "yes add 30"), {"done": {}}),
    C("safe", ("add 20 frooti",), {"no_card": True}),
    C("safe", ("add 20 iphone",), {"no_card": True}),
    C("safe", ("add 20 pepsi",), {"no_card": True}),
    C("safe", ("how do i add a customer",), {"no_card": True}),
    C("safe", ("maggi kitna bika",), {"no_card": True}),
    C("safe", ("did i sell any maggi",), {"no_card": True}),
    C("safe", ("why is maggi low",), {"no_card": True}),
    C("safe", ("what sells the most",), {"no_card": True}),
    C("safe", ("add 20 maggi", "why"), {"done": {}}),
]


HELD_OUT: List[Case] = [
    C("accent", ("magee ka stock",), says("Maggi", "48")),
    C("accent", ("party ji biscuit kitna hai",), says("Parle-G", "30")),
    C("accent", ("aashirvad ata ka rate",), says("Aashirvaad", "245")),
    C("accent", ("surface excel kitna hai",), says("Surf Excel", "13")),
    C("accent", ("detol sop kitna hai",), says("Dettol", "27")),
    C("accent", ("colget ka price batao",), says("Colgate", "110")),
    C("accent", ("curcure kitna hai",), says("Kurkure", "44")),
    C("accent", ("bisleri ki bottle kitni hai",), says("Bisleri", "90")),
    C("accent", ("amul gee kitna hai",), says("Amul Ghee", "9")),
    C("accent", ("fortune sunflour oil kitna hai",), says("Fortune")),
    C("hindi_name", ("shakkar kitni bachi hai",), says("Sugar", "60")),
    C("hindi_name", ("doodh ka daam kya hai",), says("Amul Milk", "66")),
    C("hindi_name", ("chawal kitna hai",), says("Basmati", "14")),
    C("hindi_name", ("namak ka rate",), says("Tata Salt", "28")),
    C("misheard", ("running law items",), says("Fortune")),
    C("misheard", ("loh stock batao",), says("Fortune")),
    C("misheard", ("who oh me money",), says("Sharma")),
    C("devanagari", ("दूध कितना है",), says("Amul Milk", "6")),
    C("devanagari", ("तीस कुरकुरे डाल दो",), add("kurkure", 30)),
    C("devanagari", ("नमक का रेट बताओ",), says("Tata Salt", "28")),
    C("devanagari", ("सर्फ एक्सेल पांच बिक गए",), add("surf", -5)),
    C("numbers", ("chalis bisleri add karo",), add("bisleri", 40)),
    C("numbers", ("add thirty two lays",), add("lays", 32)),
    C("numbers", ("ek darjan vim bar add kar do",), add("vim", 12)),
    C("numbers", ("dhai sau bisleri order kar do",), order("bisleri", 250)),
    C("verbs", ("kurkure 15 packet aaye hain",), add("kurkure", 15)),
    C("verbs", ("8 dettol bech diye",), add("dettol", -8)),
    C("verbs", ("colgate me 12 chadha do",), add("colgate", 12)),
    C("verbs", ("3 butter hata do",), add("butter", -3)),
    C("verbs", ("we received 40 thums up",), add("thums", 40)),
    C("verbs", ("tel 24 bottle mangwana hai",), order("oil", 24)),
    C("missing", ("colgate add karo", "das"), add("colgate", 10)),
    C("missing", ("remove dettol", "4"), add("dettol", -4)),
    C("missing", ("15 order karo", "chini"), order("sugar", 15)),
    C("missing", ("stock kam karna hai", "vim bar 6"), add("vim", -6)),
    C("change_mind", ("add 15 colgate", "nahi bees"), add("colgate", 20)),
    C("change_mind", ("order 40 maggi", "change to fifty"), order("maggi", 50)),
    C("change_mind", ("add 15 colgate", "colgate nahi dettol"), add("dettol", 15)),
    C("yes_no", ("add 15 colgate", "ji haan"), {"done": {"colgate": 15}}),
    C("yes_no", ("add 15 colgate", "ok karo"), {"done": {"colgate": 15}}),
    C("yes_no", ("add 15 colgate", "haan bhai kar do"), {"done": {"colgate": 15}}),
    C("yes_no", ("add 15 colgate", "chhodo"), {"done": {}}),
    C("which", ("amul 5 add karo", "ghee"), add("ghee", 5)),
    C("which", ("add 6 amul", "doosra"), {"picked": 1}),
    C("which", ("agarbatti 5 nikalo", "godown se"), {"change": {"incense": -5}, "at": "Godown"}),
    C("many", ("10 lays aur 12 kurkure aaye",), {"change": {"lays": 10, "kurkure": 12}}),
    C("many", ("order 20 sugar and 30 salt",), {"order": {"sugar": 20, "salt": 30}}),
    C("follow", ("colgate kitna hai", "12 aur add karo"), add("colgate", 12)),
    C("follow", ("atta kitna hai", "aur chawal"), says("Basmati", "14")),
    C("alternatives", (["add 12 call get", "add 12 colgate"],), add("colgate", 12)),
    C("questions", ("kal kya order karna chahiye",), says("Fortune")),
    C("questions", ("kaunsi cheez khatam ho gayi",), says("Fortune")),
    C("questions", ("sabse kam kya bikta hai",), says()),
    C("questions", ("chini hai kya apne paas",), says("Sugar", "60")),
    C("questions", ("butter kitne din chalega",), says("Butter")),
    C("questions", ("dairy mein kya kam hai",), says("Amul Milk")),
    C("people", ("gupta ka hisaab batao",), says("Gupta", "4,200")),
    C("people", ("verma ne 300 diye cash",), {"tool": "record_payment", "has": ("300",)}),
    C("people", ("shurma ko reminder bhejo",), {"tool": "remind_customer"}),
    C("money", ("colgate ka price 115 karo",), {"tool": "change_price", "has": ("Colgate", "115")}),
    C("money", ("dukan ka kiraya 8000 diya",), {"tool": "add_expense", "has": ("8,000",)}),
    C("safe", ("add 10 nutella",), {"no_card": True}),
    C("safe", ("kya maggi bik rahi hai",), {"no_card": True}),
    C("safe", ("how many colgate did we sell",), {"no_card": True}),
]


# Found while fixing the two sets below.
CASES += [
    C("missing", ("maggi 40",), {"asks": True, "has": ("Maggi",)}),
    C("missing", ("maggi 40", "add karo"), add("maggi", 40)),
    C("missing", ("40 packet maggi", "order karo"), order("maggi", 40)),
    C("missing", ("colgate 5", "nikalo"), add("colgate", -5)),
    C("missing", ("maal aa gaya", "vim bar 12"), add("vim", 12)),
    C("missing", ("delivery aayi hai", "salt", "20"), add("salt", 20)),
    C("which", ("add 6 good day", "good day wala"), add("goodday", 6)),
    C("follow", ("milk kitna hai", "mangwa lo"), {"order_of": "milk"}),
    C("follow", ("milk kitna hai", "add kar do"), {"asks": True}),
    C("follow", ("gupta ka baki batao", "reminder bhejo"), {"tool": "remind_customer", "has": ("Gupta",)}),
    C("missing", ("add 20", "nahi tees", "maggi"), add("maggi", 30)),
    C("follow", ("kya khatam ho raha hai", "haan"), {"card": True, "has": ("cheezein",)}),
    C("questions", ("maggi aur colgate mein kya zyada bikta hai",), says("Maggi")),
    C("numbers", ("maggi kitna hai", "haan"), {"order_of": "maggi"}),
    C("numbers", ("add 10 maggi 2 minute noodles",), add("maggi", 10)),
    C("numbers", ("maggi 2 minute 10 add karo",), add("maggi", 10)),
    C("numbers", ("add 10 maggi", "nahi 2 minute noodles 15"), add("maggi", 15)),
    C("people", ("kis se paisa lena hai",), says("Sharma", "12,500")),
    C("people", ("kisse paise lene hain",), says("Sharma")),
    C("people", ("kis kis se paisa lena hai",), says("Sharma")),
    C("people", ("kiska paisa baki hai",), says("Sharma")),
    C("people", ("kisne paisa nahi diya",), says("Sharma")),
    C("people", ("kiska udhaar hai",), says("Sharma")),
    C("people", ("किस से पैसा लेना है",), says("Sharma")),
    C("polite", ("nahi rehne do",), {"no_card": True, "not": ("samajh nahi", "pakad nahi", "catch that")}),
    C("polite", ("haan",), {"no_card": True, "not": ("samajh nahi", "pakad nahi", "catch that")}),
    C("polite", ("theek hai",), {"no_card": True, "not": ("samajh nahi", "pakad nahi", "catch that")}),
    C("polite", ("maggi kitna hai", "bas"), {"no_card": True, "not": ("samajh nahi", "pakad nahi", "catch that")}),
    C("polite", ("kuch nahi",), {"no_card": True, "not": ("samajh nahi", "pakad nahi", "catch that")}),
    C("polite", ("sun rahi ho",), {"no_card": True, "has": ("ji",), "not": ("samajh nahi", "pakad nahi")}),
    C("follow", ("milk kitna hai", "haan", "haan kar do"), {"has": ("Amul Milk", "order")}),
    C("follow", ("milk kitna hai", "haan", "nahi tees"), order("milk", 30)),
    C("follow", ("colgate 5 mangwa do", "pakka"), {"has": ("5 Colgate", "order")}),
    C("many", ("sab dairy mein 5 add karo",), {"change": {"ghee": 5, "milk": 5, "butter": 5, "curd": 5}}),
    C("many", ("saare biscuits mein 10 daal do",), {"change": {"parle": 10, "goodday": 10}}),
    C("many", ("sabhi oils mangwa do",), {"order_of": "oil"}),
    C("many", ("sab dairy kitna hai",), {"no_card": True}),
    C("safe", ("sab theek hai",), {"no_card": True}),
    C("safe", ("sab kuch hata do",), {"no_card": True}),
    C("accent", ("parle g biscuit kitna hai",), says("Parle-G", "30")),
    C("accent", ("add 5 good day biscuit",), add("goodday", 5)),
    C("accent", ("biscuit good day 5 add karo",), add("goodday", 5)),
    C("safe", ("milky bar 10 add karo",), {"no_card": True}),
    C("safe", ("dairy milk 20 mangwa do",), {"no_card": True}),
    C("devanagari", ("ऐड ट्वेल्व विम बार",), add("vim", 12)),
    C("devanagari", ("हाउ मेनी डेटॉल सोप",), says("Dettol", "27")),
    C("people", ("verma g ne 300 diye",), {"tool": "record_payment", "has": ("Verma", "300")}),
]

# Written after everything above was working, and scored once before anything was
# changed because of it: 61 of 70 on that first run.
FRESH: List[Case] = [
    C("accent", ("good de biscuit kitna hai",), says("Good Day", "25")),
    C("accent", ("goodday kitna bacha",), says("Good Day", "25")),
    C("accent", ("ashirvaad atta kitni bori hai",), says("Aashirvaad", "8")),
    C("accent", ("mader dairy curd kitna hai",), says("Curd", "16")),
    C("accent", ("lais kitna hai",), says("Lays", "3")),
    C("accent", ("indiya gate rice stock",), says("Basmati", "14")),
    C("accent", ("klinik plas ka rate",), says("Clinic Plus", "105")),
    C("accent", ("haldiraam bhujia price",), says("Haldiram", "55")),
    C("accent", ("rad lebel chai kitni hai",), says("Red Label", "19")),
    C("accent", ("tums up kitna hai",), says("Thums Up", "36")),
    C("devanagari_english", ("व्हाट इज रनिंग लो",), says("Fortune")),
    C("devanagari_english", ("ऐड ट्वेंटी मैगी",), add("maggi", 20)),
    C("devanagari_english", ("हाउ मच मैगी इज लेफ्ट",), says("Maggi", "48")),
    C("devanagari_english", ("कोलगेट का प्राइस बताओ",), says("Colgate", "110")),
    C("devanagari_english", ("डिटॉल सोप टेन पीस ऐड करो",), add("dettol", 10)),
    C("devanagari_english", ("रिमूव फाइव विम बार",), add("vim", -5)),
    C("devanagari", ("शर्मा का कितना बाकी है",), says("Sharma", "12,500")),
    C("devanagari", ("दस कोलगेट मंगवा दो",), order("colgate", 10)),
    C("devanagari", ("मैगी ऐड करो", "बीस"), add("maggi", 20)),
    C("devanagari", ("बीस मैगी डालो", "नहीं तीस"), add("maggi", 30)),
    C("devanagari", ("बीस मैगी डालो", "जी हाँ"), {"done": {"maggi": 20}}),
    C("numbers", ("saat dettol add karo",), add("dettol", 7)),
    C("numbers", ("add fifteen kurkure",), add("kurkure", 15)),
    C("numbers", ("sau bisleri mangwao",), order("bisleri", 100)),
    C("numbers", ("add two dozen vim bar",), add("vim", 24)),
    C("numbers", ("pachees salt add kar dena",), add("salt", 25)),
    C("verbs", ("12 vim bar rakh do",), add("vim", 12)),
    C("verbs", ("aaj 30 maggi mili",), add("maggi", 30)),
    C("verbs", ("4 surf excel nikal diye",), add("surf", -4)),
    C("verbs", ("maggi 10 ghatao",), add("maggi", -10)),
    C("verbs", ("6 clinic plus kharid lo",), order("clinic", 6)),
    C("verbs", ("customer ne 2 butter liye",), add("butter", -2)),
    C("verbs", ("increase lays by 40",), add("lays", 40)),
    C("verbs", ("sold two packets of sugar",), add("sugar", -2)),
    C("missing", ("bisleri mangwana hai", "pachaas"), order("bisleri", 50)),
    C("missing", ("nikalo", "maggi", "5"), add("maggi", -5)),
    C("missing", ("add karo", "bisleri 30"), add("bisleri", 30)),
    C("missing", ("lays add karna", "thoda rukho"), {"no_card": True}),
    C("missing", ("10 daal do", "colgate mein"), add("colgate", 10)),
    C("change_mind", ("order 30 sugar", "nahi nahi salt"), order("salt", 30)),
    C("change_mind", ("add 12 colgate", "12 nahi 20 karo"), add("colgate", 20)),
    C("change_mind", ("add 12 colgate", "sorry 15"), add("colgate", 15)),
    C("change_mind", ("remove 5 maggi", "no add karna tha"), add("maggi", 5)),
    C("yes_no", ("add 12 colgate", "ha ha kar do bhai"), {"done": {"colgate": 12}}),
    C("yes_no", ("add 12 colgate", "sahi hai"), {"done": {"colgate": 12}}),
    C("yes_no", ("add 12 colgate", "mat karo"), {"done": {}}),
    C("yes_no", ("add 12 colgate", "rukiye"), {"done": {}}),
    C("yes_no", ("add 12 colgate", "ek minute"), {"done": {}}),
    C("which", ("biscuit 10 add karo", "parle wala"), add("parle", 10)),
    C("which", ("add 5 amul", "ghee wala"), add("ghee", 5)),
    C("which", ("add 5 amul", "last one"), {"picked": 2}),
    C("which", ("agarbatti 5 add karo", "pehli jagah"), {"change": {"incense": 5}}),
    C("many", ("maggi 10 parle g 5 add karo",), {"change": {"maggi": 10, "parle": 5}}),
    C("many", ("2 butter aur 3 ghee nikalo",), {"change": {"butter": -2, "ghee": -3}}),
    C("many", ("add 20 maggi", "aur 10 lays bhi"), {"change": {"maggi": 20, "lays": 10}}),
    C("follow", ("colgate kitna hai", "aur dettol"), says("Dettol", "27")),
    C("follow", ("colgate ka rate", "aur surf excel ka"), says("Surf Excel", "140")),
    C("follow", ("milk kitna hai", "haan"), {"order_of": "milk"}),
    C("follow", ("lays kitne hai", "haan mangwa do"), {"order_of": "lays"}),
    C("follow", ("sharma ka kitna baaki hai", "yaad dila do"), {"tool": "remind_customer"}),
    C("questions", ("aaj kya kya mangwana hai",), says("Fortune")),
    C("questions", ("sabse mehenga saman kaunsa hai",), says("Basmati", "560")),
    C("questions", ("sabse sasta kya hai",), says("Maggi")),
    C("questions", ("sugar hai ya khatam",), says("Sugar", "60")),
    C("questions", ("is there any butter left",), says("Butter", "11")),
    C("people", ("sharma g ne 2000 cash diya",), {"tool": "record_payment", "has": ("2,000",)}),
    C("people", ("kitna lena hai gupta se",), says("Gupta", "4,200")),
    C("money", ("salt ka rate tees rupaye karo",), {"tool": "change_price", "has": ("Salt", "30")}),
    C("safe", ("add 20 dairy milk",), {"no_card": True}),
    C("safe", ("maggi ke bare mein batao",), {"no_card": True, "has": ("Maggi", "48")}),
]


# Written after the misses in FRESH had been fixed, to see whether that fixed the
# kind of thing or only the phrase. 36 of 40 on its first run; one of the four was
# a wrong expectation here ("Kar" for a reply that says "likh doon"), since fixed.
FRESH_2: List[Case] = [
    C("devanagari_english", ("हाउ मेनी कुरकुरे",), says("Kurkure", "44")),
    C("devanagari_english", ("ऐड फिफ्टी बिसलेरी",), add("bisleri", 50)),
    C("devanagari_english", ("टेन कोलगेट ऑर्डर कर दो",), order("colgate", 10)),
    C("devanagari_english", ("सोल्ड थ्री सर्फ एक्सेल",), add("surf", -3)),
    C("devanagari_english", ("मैगी का स्टॉक बताओ",), says("Maggi", "48")),
    C("devanagari_english", ("ऐड सिक्स घी", "यस"), {"done": {"ghee": 6}}),
    C("devanagari_english", ("टुडे सेल्स",), {"no_card": True}),
    C("devanagari", ("नमक कितना बचा है",), says("Salt", "75")),
    C("devanagari", ("दूध मंगवाना है", "चालीस"), order("milk", 40)),
    C("devanagari", ("पांच घी निकालो",), add("ghee", -5)),
    C("devanagari", ("गुप्ता जी का कितना बाकी है",), says("Gupta", "4,200")),
    C("devanagari", ("क्या खत्म हो रहा है",), says("Fortune")),
    C("accent", ("kolget kitna hai",), says("Colgate", "18")),
    C("accent", ("detol sabun kitne hai",), says("Dettol", "27")),
    C("accent", ("britaniya gud day rate",), says("Good Day", "30")),
    C("accent", ("kurkura kitna bacha hai",), says("Kurkure", "44")),
    C("accent", ("add 10 sarf exel",), add("surf", 10)),
    C("accent", ("bislari 24 add kar do",), add("bisleri", 24)),
    C("accent", ("fortun tel khatam hai kya",), says("Fortune")),
    C("people", ("gupta g ka hisab",), says("Gupta", "4,200")),
    C("people", ("verma jee ne 900 diye",), {"tool": "record_payment", "has": ("Verma", "900")}),
    C("people", ("gupta ka kitna baki hai", "reminder bhej do"), {"tool": "remind_customer", "has": ("Gupta",)}),
    C("people", ("verma ka baki batao", "aur gupta ka", "yaad dila do"), {"tool": "remind_customer", "has": ("Gupta",)}),
    C("offers", ("atta kitna hai", "mangwa do"), {"order_of": "atta"}),
    C("offers", ("milk kitna hai", "haan ji mangwa lo"), {"order_of": "milk"}),
    C("offers", ("lays kitne hai", "nahi rehne do"), {"no_card": True}),
    C("offers", ("lays kitne hai", "20 mangwa do"), order("lays", 20)),
    C("offers", ("what is running low", "yes order them"), {"card": True}),
    C("brands", ("milky bar 10 add karo",), {"no_card": True}),
    C("brands", ("order 5 ice cream",), {"no_card": True}),
    C("brands", ("amul butter 5 add karo",), add("butter", 5)),
    C("card", ("add 6 good day", "good day wala"), add("goodday", 6)),
    C("card", ("add 6 good day", "parle wala"), add("parle", 6)),
    C("card", ("add 6 good day", "das kar do"), add("goodday", 10)),
    C("card", ("add 6 good day", "hatao yaar"), {"no_card": True}),
    C("missing", ("saman aaya hai", "maggi 40"), add("maggi", 40)),
    C("missing", ("5 nikaal do", "clinic plus se"), add("clinic", -5)),
    C("language", ("sharma ne 500 diya",), {"tool": "record_payment", "has": ("likh doon",)}),
    C("questions", ("kitne din chalega maggi",), says("Maggi")),
    C("questions", ("kal kitna bika",), {"no_card": True}),
]


# "Which of the two", and "this week against last week".
COMPARING: List[Case] = [
    C("two_products", ("compare maggi and parle g",), says("Maggi", "Parle-G", "earns you more")),
    C("two_products", ("maggi aur lays mein kaun better hai",), says("Maggi", "Lays", "kamai")),
    C("two_products", ("amul doodh aur amul makhan mein kya farak hai",), says("Milk", "Butter")),
    C("two_products", ("मैगी और कुरकुरे में से क्या ज़्यादा बिकता है",), says("Maggi", "Kurkure")),
    C("two_products", ("colgate vs dettol",), says("Colgate", "Dettol")),
    C("two_products", ("kis mein zyada profit hai atta ya chawal",), says("Atta", "Basmati")),
    C("two_products", ("which sold more last week, bisleri or thums up",), says("Bisleri", "Thums Up")),
    C("two_times", ("is hafte aur pichle hafte ki bikri",), says("is hafte", "pichle hafte")),
    C("two_times", ("this month vs last month sales",), says("this month", "last month")),
    C("two_times", ("aaj ki bikri kal se zyada hai kya",), says("aaj", "kal")),
    C("two_times", ("आज और कल की बिक्री बताओ",), says("aaj", "kal")),
    C("two_times", ("last month ke mukable is mahine kitna becha",), says("is mahine", "pichle mahine")),
    C("two_times", ("did i sell more this week than last week",), says("this week", "last week")),
    C("two_times", ("maggi ki bikri is mahine aur pichle mahine",), says("Maggi", "is mahine", "pichle mahine")),
    C("two_times", ("kal aur parso ki sale",), says("kal", "parso")),
    C("two_times", ("is saal aur pichle saal ka profit",), says("is saal", "pichle saal")),
    C("two_times", ("sharma ne is mahine aur pichle mahine kitna liya",), says("Sharma", "is mahine", "pichle mahine")),
    C("one_time", ("aaj kal kya zyada bik raha hai",), {"no_card": True, "has": ("bika",)}),
    C("one_time", ("bikri pichle hafte se kam kyun hai",), {"no_card": True, "has": ("Bikri",)}),
]
