"""Nova understands people: accents, Hindi, half sentences, second thoughts.

The conversations are in ``evals/kirana.py`` and the mangled names in
``evals/accents.py``; both can be run on their own to see where things stand.
"""

import testkit  # noqa: F401  (sets OFFLINE_MODE)

import asyncio

import hearing
import offers
import pending
import pytest
import stock_talk
import voice_cloud
import voice_text
from evals import accents, kirana, speech


@pytest.fixture(scope="module")
def facts():
    return speech.seed()


def test_every_developed_conversation_is_understood():
    results = asyncio.run(speech.run(kirana.CASES, "dev"))
    failed = [(case.turns, wrong) for case, wrong, _ in results if wrong]
    assert not failed, failed


def test_unseen_conversations_hold_up():
    results = asyncio.run(speech.run(kirana.HELD_OUT, "held"))
    good = sum(not wrong for _, wrong, _ in results)
    assert good / len(results) >= 0.93, [(c.turns, w) for c, w, _ in results if w]


@pytest.mark.parametrize("shop", sorted(accents.CATALOG))
def test_mangled_names_are_found_and_never_swapped(shop):
    for strength in (1, 3):
        r = accents.trial(shop, strength)
        assert r["found"] + r["asked"] >= 93, (strength, r["misses"][:8])
        assert r["wrong"] <= 1, r["wrongs"][:5]
    assert not r["invented"], r["invented"]


def test_the_accent_trial_can_fail(monkeypatch):
    # With no ear for accents it has to notice, or it proves nothing.
    monkeypatch.setattr(hearing, "MIN_ALIKE", 1.01)
    monkeypatch.setattr(hearing, "MIN_ALIKE_SHORT", 1.01)
    assert accents.trial("kirana", 3)["found"] < 60


@pytest.mark.parametrize("said,plain", [
    ("कितना बचा है", "kitna bacha hai"), ("मंगवाना", "mangwana"), ("दूध", "dudh"), ("bees", "20"), ("dedh sau", "150"),
    ("dhai hazaar", "2500"), ("twenty five", "25"), ("do darjan", "24"), ("kar do", "kar do"), ("how do i", "how do i"),
    ("teen sau pachaas", "350"), ("ek lakh", "1 lakh"),
])
def test_script_and_numbers(said, plain):
    assert hearing.plain(said) == plain


@pytest.mark.parametrize("said", [
    "Sharma paid 5,000 by UPI", "add customer Ravi Kumar 98765 00009", "What's low? And who owes me money?",
    "which stock hasn't sold in 60 days", "compare Amul Milk with Amul Butter",
])
def test_a_clear_sentence_is_left_alone(facts, said):
    heard = hearing.listen(said, facts)
    assert [w for w in heard.text.split() if w[:1].isupper()] >= [w for w in said.split() if w[:1].isupper()][:1]
    assert heard.text.count("?") == said.count("?")


@pytest.mark.parametrize("said", [
    "haan", "haan ji", "yes yes", "ok kar do", "theek hai kar do", "bilkul", "हाँ कर दो", "done", "go ahead", "haan bhai kar do na",
])
def test_yes(said):
    assert pending.is_confirmation(said) and not pending.is_cancellation(said)


@pytest.mark.parametrize("said", [
    "tees kar do", "haan lekin 20", "haan par rate kya hai", "yes add 30", "ok but how much is parle g", "nahi", "delete kar do",
    "maggi kar do", "haan aur maggi bhi",
])
def test_not_a_yes(said):
    assert not pending.is_confirmation(said)


@pytest.mark.parametrize("said", ["nahi", "rehne do", "arre nahi yaar", "no, cancel that", "nahi chahiye", "रहने दो", "never mind"])
def test_no(said):
    assert pending.is_cancellation(said) and not pending.is_confirmation(said)


@pytest.mark.parametrize("said", ["nahi 30", "nahi parle g", "invoice no", "no make it thirty"])
def test_not_only_a_no(said):
    assert not pending.is_cancellation(said)


def test_every_yes_and_no_survives_being_listened_to(facts):
    changed = {
        w: hearing.listen(w, facts).text
        for w in sorted(pending._YES | pending._NO)
        if pending.is_confirmation(w) != pending.is_confirmation(hearing.listen(w, facts).text)
        or pending.is_cancellation(w) != pending.is_cancellation(hearing.listen(w, facts).text)
    }
    assert not changed
    assert pending.is_confirmation(hearing.listen("ekdum pakka", facts).text)


def test_low_stock_in_a_category_is_not_a_delivery(facts):
    for said in ("low stock in snacks", "what came in today", "how many did i add"):
        assert stock_talk.read(hearing.listen(said, facts), facts) is None


# ---------------------------------------------------------------------------
# What is said aloud
# ---------------------------------------------------------------------------

def test_hindi_is_spoken_in_its_own_script():
    said = voice_text.speech("**Amul Milk** ke **6 pcs** hain, thoda kam hai. **40** mangwa loon?\n\n| a | b |", True)
    assert said == {"text": "Amul Milk के 6 पीस हैं, थोड़ा कम है। 40 मंगवा लूँ?", "lang": "hi-IN"}


def test_english_money_is_said_the_right_way_round():
    said = voice_text.speech("**Sharma** owes **₹12,500.00**.\n\n> note", False)
    assert said == {"text": "Sharma owes 12,500 rupees.", "lang": "en-IN"}


def test_nothing_hindi_is_left_for_an_english_mouth():
    """Every Hindi word Nova says in these conversations is in the dictionary."""
    left = set()

    async def talk():
        for i, case in enumerate(kirana.CASES):
            for state in await speech.converse(case, f"say{i}", None):
                said = state.get("speech")
                if said and said["lang"] == "hi-IN":
                    left.update(voice_text.unwritten(said["text"]))

    speech.seed()
    asyncio.run(talk())
    assert not left, sorted(left)


def test_the_natural_voice_is_off_until_asked_for(monkeypatch):
    monkeypatch.delenv("NOVA_CLOUD_VOICE", raising=False)
    assert voice_cloud.say("Namaste", "hi-IN") == (None, "off")


def test_the_natural_voice_is_cached_and_capped(monkeypatch):
    asked = []
    monkeypatch.setenv("NOVA_CLOUD_VOICE", "Sulafat")
    monkeypatch.setattr(voice_cloud, "_post", lambda body: asked.append(body) or b"mp3")
    monkeypatch.setattr(voice_cloud, "_used", {})
    voice_cloud._clips.clear()
    assert voice_cloud.say("नमस्ते", "hi-IN") == (b"mp3", "")
    assert voice_cloud.say("नमस्ते", "hi-IN") == (b"mp3", "")
    assert len(asked) == 1, "a line said before is not paid for twice"
    assert asked[0]["voice"] == {"languageCode": "hi-IN", "name": "hi-IN-Chirp3-HD-Sulafat"}
    monkeypatch.setattr(voice_cloud, "MONTHLY_CHARS", 10)
    assert voice_cloud.say("kuch aur, thoda lamba", "hi-IN") == (None, "monthly limit reached")


def test_the_natural_voice_failing_is_not_an_error(monkeypatch):
    def broken(body):
        raise TimeoutError("slow")

    monkeypatch.setenv("NOVA_CLOUD_VOICE", "Sulafat")
    monkeypatch.setattr(voice_cloud, "_post", broken)
    voice_cloud._clips.clear()
    assert voice_cloud.say("hello there", "en-IN") == (None, "unavailable")


def test_a_strength_is_part_of_the_name():
    """At a chemist's, "Dolo 650" is a tablet and never 650 of anything."""
    from testkit import seed as put

    shop = put(
        [
            {"id": "m_dolo", "barcode": "M1", "name": "Dolo 650", "stock": 30, "min_threshold": 5, "category": "Tablets"},
            {"id": "m_para", "barcode": "M2", "name": "Paracetamol 500mg", "stock": 40, "min_threshold": 5, "category": "Tablets"},
        ],
        company_id="chemist_eval",
    )

    def change(said):
        read = stock_talk.read(hearing.listen(said, shop), shop)
        return read and (read.op, [(i.products, i.quantity) for i in read.items], read.missing)

    assert change("dolo 650") is None, "a name alone is a question about it"
    assert change("dolo 650 add karo") == ("in", [(["m_dolo"], None)], "quantity")
    assert change("add 10 dolo 650") == ("in", [(["m_dolo"], 10)], "")
    assert change("dolo 650 20 add karo") == ("in", [(["m_dolo"], 20)], "")
    assert change("paracetamol 500 mg 10 nikalo") == ("out", [(["m_para"], 10)], "")
    assert change("paracetamol 500 add karo") == ("in", [(["m_para"], None)], "quantity")


@pytest.mark.parametrize("said, offer, yes", [
    ("haan", "order 40 units of Amul Milk 1L", True),
    ("haan ji mangwa lo", "order 40 units of Amul Milk 1L", True),
    ("yes order them", "order what each low stock item needs", True),
    ("yaad dila do", "remind Sharma Traders to pay", True),
    ("20 mangwa do", "order 40 units of Amul Milk 1L", False),
    ("maggi mangwa do", "order 40 units of Amul Milk 1L", False),
    ("nahi mat mangwao", "order 40 units of Amul Milk 1L", False),
    ("add kar do", "order 40 units of Amul Milk 1L", False),
    ("mangwa do", "", False),
])
def test_taking_up_an_offer(said, offer, yes):
    assert offers.accepted(said, offer) is yes


AWKWARD_NAMES = [
    "Maggi 2-Minute Noodles 70g", "7up 750ml", "5 Star Chocolate 40g", "3 Roses Tea 250g", "Dolo 650", "Paracetamol 500mg",
    "A4 Paper 500 Sheets", "Nail 2 inch", "Nail 3 inch", "PVC Pipe 4 inch", "50-50 Biscuit 100g", "Boost 3x Stamina 500g",
    "Hide & Seek 120g", "Coca-Cola 1.25L", "No. 1 Soap 100g", "Good Knight 45 Nights Refill", "Cable 1.5 sq mm 90m",
    "24 Mantra Organic Atta 5kg", "T-Shirt Size 42 Blue", "9W LED Bulb",
]


@pytest.mark.parametrize("shop", [*sorted(accents.CATALOG), "awkward"])
def test_a_number_in_a_name_is_never_counted(shop):
    """"Order 72 Maggi 2-Minute Noodles" once put 144 on the card."""
    names = AWKWARD_NAMES if shop == "awkward" else list(accents.CATALOG[shop])
    store = accents._facts(names)
    wrong = []
    for p in store.products:
        for said, op, n in (
            (f"order 72 units of {p.name}", "order", 72), (f"add 10 {p.name.lower()}", "in", 10), (f"{p.name} 25 add karo", "in", 25),
        ):
            change = stock_talk.read(hearing.listen(said, store), store)
            items = [(p.id in i.products, i.quantity) for i in change.items] if change else []
            if change is None or change.op != op or items != [(True, n)]:
                wrong.append((said, items))
    assert not wrong, wrong


def test_a_line_asked_for_twice_is_made_once(monkeypatch):
    import threading

    made, go = [], threading.Event()

    def slow(body):
        made.append(body)
        go.wait(2)
        return b"mp3"

    monkeypatch.setenv("NOVA_CLOUD_VOICE", "Sulafat")
    monkeypatch.setattr(voice_cloud, "_post", slow)
    monkeypatch.setattr(voice_cloud, "_used", {})
    voice_cloud._clips.clear()
    voice_cloud.ahead({"text": "अभी बताती हूँ", "lang": "hi-IN"})
    threading.Timer(0.1, go.set).start()
    assert voice_cloud.say("अभी बताती हूँ", "hi-IN") == (b"mp3", "")
    assert len(made) == 1
    assert not voice_cloud._making
