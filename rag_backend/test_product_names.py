"""Nova calls a product by the name it was saved with, on screen and aloud.

"Floor Cleaner 1 L" used to come out as "Floor Cleaner L", and "Coconut Hair
Oil 200 ml" as "Coconut Hair Oil 200", while the table below had them right.
"""

import testkit  # noqa: F401  (sets OFFLINE_MODE)

import asyncio
from datetime import datetime, timedelta, timezone

import embedder
import pytest
import voice_text
from evals import recorded

CID = "product-names"
SIZES = ["Floor Cleaner 1 L", "Toor Dal 1 kg", "Coconut Hair Oil 200 ml", "Desi Ghee 500 ml", "Glucose Biscuits 250 g"]
QUESTIONS = {
    "English": ("best sellers", "what is running low"),
    "Hinglish": ("best sellers dikhao", "kya khatam ho raha hai"),
    "Hindi": ("सबसे ज़्यादा क्या बिकता है", "क्या खत्म हो रहा है"),
}


@pytest.fixture(autouse=True)
def meanings_by_google():
    embedder.set_embedder(recorded.Recorded())
    yield
    embedder.set_embedder(None)


def shop(*names):
    """All of [names] sell, the first the most, and all are running low."""
    sold = (datetime.now(timezone.utc) - timedelta(days=2)).isoformat()
    return testkit.seed(
        [
            {
                "id": f"n{i}", "barcode": f"9900{i}", "name": name, "category": "General", "stock": 3, "min_threshold": 10,
                "cost_price": 40, "selling_price": 60, "location": "Front",
            }
            for i, name in enumerate(names)
        ],
        company_id=CID,
        transactions=[
            {"id": f"s{i}", "productId": f"n{i}", "type": "stock_out", "quantity": 90 - 10 * i, "date": sold} for i in range(len(names))
        ],
    )


def ask(facts, question):
    """(the sentence on screen, the sentence said aloud, everything)"""
    from graph import rag_pipeline

    state = asyncio.run(rag_pipeline.ainvoke({
        "question": question, "alternatives": [], "retries": 0, "history": [], "company_id": CID, "business_type": "retail_store",
        "session_id": f"names-{question}-{len(facts.products)}-{facts.products[0].name}", "facts": facts, "permissions": {"*"},
        "client_actions": True,
    }))
    return voice_text.opening(state["generation"]), state["speech"]["text"], state


@pytest.mark.parametrize("name", [
    *SIZES, "Atta 1.5 kg", "LED Bulb 9 W", "Maggi 2-Minute Noodles 70g",
    "Aashirvaad Superior MP Whole Wheat Atta 5 kg",
])
@pytest.mark.parametrize("language", QUESTIONS)
def test_a_name_keeps_its_size(language, name):
    facts = shop(name)
    for question in QUESTIONS[language]:
        shown, said, _ = ask(facts, question)
        assert name in shown, question
        assert name in said, question


@pytest.mark.parametrize("language", QUESTIONS)
def test_several_names_in_one_sentence(language):
    shown, said, _ = ask(shop(*SIZES[:3]), QUESTIONS[language][1])
    for name in SIZES[:3]:
        assert name in shown
        assert name in said


def test_only_money_loses_its_paise():
    shown, said, _ = ask(shop("Basmati Rice 1.00 kg"), "price of basmati rice")
    assert "Basmati Rice 1.00 kg" in shown and "60.00" not in shown
    assert "Basmati Rice 1 kg" in said           # as anyone would read it out


def test_a_bracket_is_shown_but_not_read_out():
    shown, said, _ = ask(shop("Can't Hurt Me (Movie Tie-in Edition) - Copy 1"), "best sellers")
    assert "Can't Hurt Me (Movie Tie-in Edition) - Copy 1 sells best" in shown
    assert "Can't Hurt Me sells best" in said


def test_a_hindi_answer_is_still_spoken_in_hindi():
    _, said, state = ask(shop(*SIZES), "best sellers dikhao")
    assert state["speech"]["lang"] == "hi-IN"
    assert "ज़्यादा बिकता है" in said
    assert not voice_text.unwritten(said)


@pytest.mark.parametrize("line, said", [
    ("**The Power** kam hai.", "The Power कम है।"),
    ("Phir **Gone with the Wind** kam hai.", "फिर Gone with the Wind कम है।"),
    ("Kal 20 the, aaj 5 hain.", "कल 20 थे, आज 5 हैं।"),
])
def test_the_in_a_name_is_not_a_hindi_word(line, said):
    assert voice_text.speech(line, True)["text"] == said
