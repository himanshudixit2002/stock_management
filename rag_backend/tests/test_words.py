"""How Nova sounds: the language that was spoken, a Hindi voice for Hindi, names left alone.

Also that every sentence the app's chips send is known without the model: a tap must not wait,
cost money, or be misunderstood.
"""

import ast
import asyncio
import inspect
import json
import os
import re
import threading

import chips
import hearing
import language
import model
import money
import nova
import persona
import phrases
import pytest
import units
import voice_cloud
import voice_text
from asks import WHEN, Ask
from conftest import Talk, bill, customers, open_shop, product, sold, words_of
from evals import kirana, medical
from facts import fact_store

HERE = os.path.join(os.path.dirname(__file__), "..")


# ---------------------------------------------------------------------------
# Chips
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("about", chips.SHORT)
def test_a_chip_sends_a_sentence_that_is_known_and_means_that(grocery, about):
    known = phrases.known(chips.SHORT[about][2], fact_store.get(grocery), in_talk=False)
    assert known and known[0].do == "look" and known[0].about == about
    # In the middle of a talk, too: that is where most of them are tapped.
    assert phrases.known(chips.SHORT[about][2], fact_store.get(grocery), in_talk=True) == known


def test_the_chips_after_each_answer_are_known():
    facts = open_shop([product("Tea")])
    for about in [*chips.SHORT, "count_products", "buyers", "setup", "stock", "details", ""]:
        for when in ("", *WHEN):
            for chip in chips.after(Ask(about=about, when=when)):
                assert phrases.known(chip["prompt"], facts, in_talk=True), (about, when, chip)


@pytest.mark.parametrize("names", [[p["name"] for p in kirana.PRODUCTS], [p[1] for p in medical.P], [
    "Maggi 2-Minute Noodles 70g", "7up 750ml", "5 Star", "Good Day (75g)", "A&B Mix", "No. 1 Soap", "How Many", "Price List", "Sold Out Sticker", "What If", "The Power", "Kitna Kitna", "Day Cream", "Stock Register",
]], ids=["grocery", "chemist", "odd names"])
def test_the_chips_about_a_product_are_known_for_every_name(names):
    facts = open_shop([product(n) for n in names])
    for name in names:
        for about in ("stock", "price", "sales", "days_left", "details"):
            for chip in chips.after(Ask(about=about), name):
                known = phrases.known(chip["prompt"], facts, in_talk=True)
                assert known and [t.name for t in known[0].things] == [name], chip


def misread(name):
    """Lines of phrases.json, with [name] for the product, that do not come to what the file says."""
    facts, wrong = open_shop([product("Dove Soap"), product("Salt")], customers=customers("Sharma Traders"), vendors=[{"id": "v", "name": "Metro Wholesale"}]), []
    with open(os.path.join(HERE, "phrases.json"), encoding="utf-8") as handle:
        for row in json.load(handle):
            for line in row["lines"]:
                want = json.dumps(row["asks"], ensure_ascii=False).replace('"{n}"', "7")
                want = want.replace('"{l}"', json.dumps([{"name": name, "qty": 2}, {"name": name, "qty": 3}]))
                for gap, value in {"{p}": name, "{c}": "Sharma Traders", "{n}": "7", "{g}": "General", "{s}": "Metro Wholesale", "{l}": f"2 {name} and 3 {name}"}.items():
                    line, want = line.replace(gap, value), want.replace(gap, value)
                got = [a.to_dict() for a in phrases.known(line, facts, in_talk=False) or []]
                if got != [a.to_dict() for a in map(phrases.asks.ask_from, json.loads(want))]:
                    wrong.append((line, got))
    return wrong


def test_every_known_sentence_means_what_its_file_says():
    """No sentence with a gap in it is swallowed by another one."""
    assert not misread("Salt")


# Was wrong once. phrases.known takes the first way a pattern fits: in 'dove soap 7 add karo' the name is 'dove' and the number 'soap 7', and no other way is tried. The model has to read it
def test_a_name_of_two_words_may_stand_before_its_count():
    assert not misread("Dove Soap")


# Was wrong once. answers._sales_total: 'profit last 30 days' and 'best sellers last 7 days' are not in phrases.json, so these chips cost a call and do nothing without Google
def test_the_chips_under_the_sales_of_some_days_are_known_too():
    facts = open_shop([product("Tea")], invoices=[bill(sold("tea", 1, 10), days=d) for d in range(9)])
    for when, days in (("last_days", 7), ("last_days", 30), ("last_week", 0), ("this_year", 0), ("all", 0)):
        reply = Talk()("sales of those days please", maybe={"do": "look", "about": "sales", "when": when, "days": days})
        for chip in reply["suggestions"]:
            assert phrases.known(chip["prompt"], facts, in_talk=True), chip


# Was wrong once. hearing.latin writes गए as 'gae' and दिए as 'die', and phrases.json has 'gaye' and 'diye': what a phone hears in Hindi is never the known sentence, and waits for the model
@pytest.mark.parametrize("line, do", [("20 मैगी आ गए", "stock_in"), ("20 मैगी आए", "stock_in"), ("5 मैगी बिक गए", "stock_out"), ("शर्मा ने 500 दिए", "payment")])
def test_the_commonest_changes_are_known_in_hindi_letters_too(grocery, line, do):
    """A phone that listens to Hindi writes it like this."""
    known = phrases.known(line, fact_store.get(grocery), in_talk=False)
    assert known and known[0].do == do


def test_a_line_that_is_only_nearly_one_of_them_is_read_afresh(grocery):
    """"Who owes me" and "whom do I owe" are one word apart."""
    facts = fact_store.get(grocery)
    assert phrases.known("who owes me money", facts, False)[0].about == "owed"
    for line in ("whom do i owe money", "who does not owe me money", "kya kam nahi hai", "sales today or yesterday", "maggi kitna hai aur vim kitna hai", "20 maggi add mat karo", "do not add 20 maggi"):
        assert phrases.known(line, facts, False) is None, line


# Was wrong once. phrases._plain drops the question mark: '20 maggi aa gaye?' asks whether they came, and a card to add them opens
def test_a_question_is_not_a_delivery(grocery):
    assert Talk(grocery)("20 maggi aa gaye?")["pending_action"] is None


# ---------------------------------------------------------------------------
# Which language
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("line, spoken", [
    ("show me low stock items", "english"), ("low stock dikhao", "hinglish"), ("maggi ka stock kitna hai", "hinglish"), ("namaste", "hinglish"), ("मैगी कितनी है", "hinglish"), ("how much is left", "english"),
    ("", "english"), ("123", "english"), ("what is running low", "english"), ("aaj ki bikri", "hinglish"),
])
def test_the_language_is_the_one_that_was_used(line, spoken):
    assert language.read(line) == spoken


@pytest.mark.parametrize("line, hindi", [("what is running low", False), ("kya kam hai", True), ("क्या कम है", True), ("who owes me money", False), ("kisse paise lene hain", True), ("hello", False), ("namaste", True)])
def test_she_answers_in_it(grocery, line, hindi):
    reply = Talk(grocery)(line)
    assert (reply["speech"]["lang"] == "hi-IN") is hindi
    assert bool(re.search(r"\b(?:hai|hain|kam|lena|yahan|haazir|mangwana)\b", words_of(reply))) is hindi


def test_two_shops_that_ask_at_the_same_moment_keep_their_language_and_their_money(monkeypatch):
    """One server answers them all, and the model takes its time with each."""
    async def slow(*_, **__):
        await asyncio.sleep(0.01)
        return json.dumps({"lang": "en", "asks": [{"do": "look", "about": "worth"}]})

    open_shop([product("Tea", 10, 5)], shop="here")
    open_shop([product("Tea", 10, 5)], shop="there", company={"settings": {"billing": {"currencySymbol": "$"}}})
    monkeypatch.setattr(model, "ask_async", slow)

    async def ask_all():
        lines = [("here", "mera maal kitne ka pada hai bhai"), ("there", "tell me what all of it is worth please")] * 6
        return await asyncio.gather(*(nova.turn(Talk(shop).line(line), fact_store.get(shop)) for shop, line in lines))

    for at, reply in enumerate(asyncio.run(ask_all())):
        here = at % 2 == 0
        assert ("₹50" in reply["answer"], "$50" in reply["answer"], reply["speech"]["lang"]) == ((True, False, "hi-IN") if here else (False, True, "en-IN"))


def test_a_line_whose_words_do_not_tell_is_answered_as_the_model_heard_it(grocery):
    """"Maggi stock bolna" typed by somebody who speaks Hindi."""
    talk = Talk(grocery)
    reply = talk("maggi stock bol", raw='{"lang": "hi", "asks": [{"do": "look", "about": "stock", "things": [{"name": "Maggi 2-Minute Noodles 70g"}]}]}')
    assert reply["speech"]["lang"] == "hi-IN"


# ---------------------------------------------------------------------------
# Aloud
# ---------------------------------------------------------------------------


def test_hindi_is_spoken_in_its_own_script():
    said = voice_text.speech("**Amul Milk** ke **6 pcs** hain, thoda kam hai. **40** mangwa loon?\n\n| a | b |", True)
    assert said == {"text": "Amul Milk के 6 पीस हैं, थोड़ा कम है। 40 मंगवा लूँ?", "lang": "hi-IN"}


def test_english_money_is_said_the_right_way_round():
    assert voice_text.speech("**Sharma** owes **₹12,500.00**.\n\n> note", False) == {"text": "Sharma owes 12,500 rupees.", "lang": "en-IN"}


@pytest.mark.parametrize("line, said", [
    ("**The Power** kam hai.", "The Power कम है।"), ("Kal 20 the, aaj 5 hain.", "कल 20 थे, आज 5 हैं।"), ("Phir **Gone with the Wind** kam hai.", "फिर Gone with the Wind कम है।"),
])
def test_an_english_name_is_not_read_as_hindi(line, said):
    assert voice_text.speech(line, True)["text"] == said


@pytest.mark.parametrize("name", ["Floor Cleaner 1 L", "Toor Dal 1 kg", "Coconut Hair Oil 200 ml", "Glucose Biscuits 250 g", "Atta 1.5 kg", "LED Bulb 9 W", "Maggi 2-Minute Noodles 70g"])
def test_a_name_keeps_its_size_on_the_screen_and_aloud(name):
    """"Floor Cleaner 1 L" used to come out as "Floor Cleaner L"."""
    open_shop([product(name, 2)])
    for line in ("what is running low", "kya kam hai"):
        reply = Talk()(line)
        assert name in words_of(reply) and name in reply["speech"]["text"]


def test_only_what_is_worth_saying_is_said_aloud(grocery):
    said = Talk(grocery)("kya kam hai")["speech"]["text"]
    assert "|" not in said and "*" not in said and len(said) < 260


def test_two_answers_are_both_said_aloud(grocery):
    reply = Talk(grocery)("vim bar kitna hai aur kisse paise lene hain batao", read=[{"do": "look", "about": "stock", "things": [{"name": "Vim Bar 200g"}]}, {"do": "look", "about": "owed"}])
    assert "Vim Bar 200g" in reply["speech"]["text"] and "17,600" in reply["speech"]["text"]


def hindi_in(node):
    """Every Hindi line in the first argument of a ``say(...)``. What is filled in is a number here."""
    if isinstance(node, ast.Constant):
        return [node.value] if isinstance(node.value, str) else []
    if isinstance(node, ast.JoinedStr):
        inner = [line for v in node.values if isinstance(v, ast.FormattedValue) for line in hindi_in(v.value)]
        return ["".join(v.value if isinstance(v, ast.Constant) else "7" for v in node.values), *inner]
    if isinstance(node, ast.IfExp):
        return hindi_in(node.body) + hindi_in(node.orelse)
    if isinstance(node, ast.BinOp):
        return hindi_in(node.left) + hindi_in(node.right)
    if isinstance(node, (ast.Tuple, ast.List)):
        return [line for e in node.elts for line in hindi_in(e)]
    if isinstance(node, ast.GeneratorExp):
        return hindi_in(node.elt)
    if isinstance(node, ast.Call) and getattr(node.func, "attr", "") == "join":
        return [line for a in node.args for line in hindi_in(a)]
    return []


def foreign(line):
    plain = re.sub(r"[*_`]", "", line).strip()
    return voice_text.unwritten(plain[:1].lower() + plain[1:])


# Was wrong once. hindi_words.txt has no 'to' (तो), 'in' (इन), 'use' (उसे), 'aisi'; and 'out' and 'choose' are not in ENGLISH_IN_HINDI: a Hindi voice says them in English
def test_every_hindi_word_of_the_code_can_be_spoken():
    left = {}
    for name in ("answers.py", "advice.py", "changes.py", "actions.py", "talk.py", "nova.py", "chips.py"):
        with open(os.path.join(HERE, name), encoding="utf-8") as handle:
            for node in ast.walk(ast.parse(handle.read())):
                if isinstance(node, ast.Call) and getattr(node.func, "id", "") == "say" and node.args:
                    for line in hindi_in(node.args[0]):
                        left.update({w: f"{name}:{node.lineno}" for w in foreign(line) if len(w) > 1})
    assert not left


# Was wrong once. hindi_words.txt has no 'bilkul' and no 'hmm', which persona.here and persona.not_found say
def test_every_hindi_line_of_her_manners_can_be_spoken():
    """``persona.py`` has its lines in functions that take ``hinglish``."""
    left, filled = {}, {"product": "7", "quantity": 5, "said": "7", "near": "7", "op": "in", "after": 9, "cost": "₹5", "parts": ["5", "6"], "now": 9, "title": "7", "mood": "short", "text": "7"}
    for name, fn in inspect.getmembers(persona, inspect.isfunction):
        asks_for = inspect.signature(fn).parameters
        if "hinglish" not in asks_for or name in {"answer_in", "action_ask", "card"} or name.startswith("_"):
            continue
        for turn in range(6):
            persona.meet(turn, "")
            for op in ("in", "out", "order"):
                given = {**filled, "op": op}
                line = fn(**{k: True if k == "hinglish" else given[k] for k in asks_for})
                left.update({w: name for w in foreign(line)})
    assert not left


# ---------------------------------------------------------------------------
# The natural voice
# ---------------------------------------------------------------------------


@pytest.fixture
def voice(monkeypatch):
    """Turned on, with a made-up Google that gives back three letters."""
    made = []
    monkeypatch.setenv("NOVA_CLOUD_VOICE", "Sulafat")
    monkeypatch.setattr(voice_cloud, "_post", lambda body: made.append(body) or b"mp3")
    return made


def test_the_natural_voice_is_off_until_somebody_turns_it_on():
    assert voice_cloud.say("Namaste", "hi-IN") == (None, "off")


def test_a_line_said_before_is_not_paid_for_twice(voice, monkeypatch):
    assert voice_cloud.say("नमस्ते", "hi-IN") == voice_cloud.say("नमस्ते", "hi-IN") == (b"mp3", "")
    assert len(voice) == 1 and voice[0]["voice"] == {"languageCode": "hi-IN", "name": "hi-IN-Chirp3-HD-Sulafat"}
    monkeypatch.setattr(voice_cloud, "MONTHLY_CHARS", 10)
    assert voice_cloud.say("kuch aur, thoda lamba", "hi-IN") == (None, "monthly limit reached")


def test_when_the_natural_voice_fails_the_phones_own_is_used(voice, monkeypatch):
    def broken(_):
        raise TimeoutError("slow")

    monkeypatch.setattr(voice_cloud, "_post", broken)
    assert voice_cloud.say("hello there", "en-IN") == (None, "unavailable")
    assert not voice_cloud._making


def test_a_line_asked_for_twice_at_once_is_made_once(monkeypatch):
    made, go = [], threading.Event()
    monkeypatch.setenv("NOVA_CLOUD_VOICE", "Sulafat")
    monkeypatch.setattr(voice_cloud, "_post", lambda body: made.append(body) or go.wait(2) and b"mp3")
    voice_cloud.ahead({"text": "अभी बताती हूँ", "lang": "hi-IN"})
    threading.Timer(0.05, go.set).start()
    assert voice_cloud.say("अभी बताती हूँ", "hi-IN") == (b"mp3", "") and len(made) == 1


# ---------------------------------------------------------------------------
# Script, amounts and packs
# ---------------------------------------------------------------------------


@pytest.mark.parametrize("said, plain", [("कितना बचा है", "kitna bacha hai"), ("मंगवाना", "mangwana"), ("दूध", "dudh"), ("ऐड ट्वेंटी मैगी", "add twenty maigi"), ("Parle-G 1,000", "parle g 1000"), ("२० पैकेट", "20 packet")])
def test_hindi_script_is_read_as_it_is_typed_on_a_phone(said, plain):
    assert hearing.plain(said) == plain


@pytest.mark.parametrize("symbol, value, said", [
    ("₹", 999, "₹999.00"), ("₹", 100000, "₹1,00,000.00"), ("₹", 12345678.9, "₹1,23,45,678.90"), ("₹", -328381.2, "-₹3,28,381.20"), ("Rs.", 328381.2, "Rs.3,28,381.20"), ("$", 328381.2, "$328,381.20"), ("", 328381.2, "3,28,381.20"),
])
def test_amounts_are_grouped_as_on_the_apps_cards(symbol, value, said):
    money.use(symbol)
    assert money.money(value) == said and money.rupees(value) == said.removesuffix(".00")


def test_packs_are_broken_down_as_the_app_does():
    assert [units.breakdown(n, "pcs", "box", 10) for n in (23, 20, 3, 0, -4)] == ["2 box 3 pcs", "2 box", "3 pcs", "0 pcs", "0 pcs"]
    assert units.breakdown(23, "pcs", "box", 1) == "23 pcs"


RULES = [
    {"id": "all", "packUnit": "box", "unitsPerPack": 2, "baseUnit": "pcs"}, {"id": "tiles", "categoryId": "tiles", "packUnit": "box", "unitsPerPack": 3, "baseUnit": "pcs"},
    {"id": "kajaria", "company": "Kajaria", "packUnit": "box", "unitsPerPack": 4, "baseUnit": "pcs"}, {"id": "big", "size": "600x600", "packUnit": "box", "unitsPerPack": 5, "baseUnit": "pcs"},
    {"id": "both", "categoryId": "tiles", "company": "Kajaria", "packUnit": "box", "unitsPerPack": 6, "baseUnit": "pcs"},
]


@pytest.mark.parametrize("without, rule", [((), "both"), (("both",), "big"), (("both", "big"), "kajaria"), (("both", "big", "kajaria"), "tiles")])
def test_the_most_exact_pack_rule_of_the_settings_wins(without, rule):
    left = [r for r in RULES if r["id"] not in without]
    for rules in (left, left[::-1]):
        assert units.resolve_rule(rules, category_id="tiles", company="kajaria ", size="600x600")["id"] == rule
    assert units.resolve_rule(RULES, category_id="paint")["id"] == "all" and units.resolve_rule([], category_id="tiles") is None


def test_a_new_product_takes_the_pack_of_its_category():
    assert units.units_for_new_product(RULES, "", category_id="tiles") == {"unit": "pcs", "baseUnit": "pcs", "packUnit": "box", "unitsPerPack": 3}
    assert units.units_for_new_product(RULES, "kg", category_id="tiles")["unitsPerPack"] == 1
    kept = units.rules_from_settings([RULES[1], "no rule", {"id": "one", "packUnit": "box", "unitsPerPack": 1, "baseUnit": "pcs"}, {"id": "same", "packUnit": "Box", "unitsPerPack": 5, "baseUnit": "box"}])
    assert [r["id"] for r in kept] == ["tiles"] and units.rules_from_settings(None) == []


def test_her_name_for_you_is_a_first_name():
    for given, said in (("asha devi", "Asha"), ("RAVI", "Ravi"), ("<script>", "Script"), ("", ""), ("D'Souza", "D'Souza")):
        persona.meet(0, given)
        assert persona.name() == said
    open_shop([product("Tea")])
    assert "Asha ji" in Talk()("hello", name="asha")["answer"]


def test_only_money_loses_its_paise():
    assert voice_text.speech("**Basmati Rice 1.50 kg** sells for **₹60.00**.", False)["text"] == "Basmati Rice 1.50 kg sells for 60 rupees."
