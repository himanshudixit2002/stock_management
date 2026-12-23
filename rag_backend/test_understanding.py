"""Nova goes by what people mean, not by the words they happen to use.

The questions are in ``evals/meaning.py``. What Google makes of each one is kept
in ``evals/meaning.vectors.json``, so nothing here needs a network; run
``tools/record_evals.py`` after adding a question.
"""

import testkit  # noqa: F401  (sets OFFLINE_MODE)

import asyncio
import json
import time

import comprehend
import embedder
import hearing
import llm as llm_factory
import pytest
import replies
import understanding
import voice_text
from evals import kirana, meaning, recorded, speech
from evals.kirana import Case


@pytest.fixture(autouse=True)
def meanings_by_google():
    """What Google really said, played back."""
    comprehend._learned.clear()
    played = recorded.Recorded()
    embedder.set_embedder(played)
    llm_factory.worked()
    yield played
    embedder.set_embedder(None)
    llm_factory.worked()


@pytest.fixture(scope="module")
def facts():
    return speech.seed()


def share(cases, tag):
    results = asyncio.run(speech.run(cases, tag))
    missed = [(case.turns, wrong) for case, wrong, _ in results if wrong]
    return 1 - len(missed) / len(results), missed


def talk(facts, *turns, session="u"):
    return asyncio.run(speech.converse(Case("x", turns, {}), session, facts))


# ---------------------------------------------------------------------------
# The same question, said other ways
# ---------------------------------------------------------------------------

@pytest.mark.parametrize("name, least", [("PRACTICE", 0.97), ("LOCKED", 0.95), ("STRANGERS", 0.93)])
def test_other_words_get_the_same_answer(name, least):
    good, missed = share(getattr(meaning, name), name.lower())
    assert good >= least, missed


def test_what_only_looks_like_a_shop_question_is_not_answered_as_one():
    good, missed = share(meaning.TRAPS, "traps")
    assert good == 1, missed


def test_everything_understood_before_still_is():
    good, missed = share(kirana.CASES, "before")
    assert good == 1, missed


@pytest.mark.parametrize("name, least", [("STRANGERS", 0.62), ("LOCKED", 0.62), ("TRAPS", 0.85), ("PRACTICE", 0.72)])
def test_without_google_most_of_it_still_works(name, least):
    embedder.set_embedder(None)
    good, missed = share(getattr(meaning, name), f"off{name.lower()}")
    assert good >= least, missed


def test_without_google_nothing_is_lost():
    embedder.set_embedder(None)
    good, missed = share(kirana.CASES, "offbefore")
    assert good == 1, missed


def test_every_question_has_been_recorded(meanings_by_google):
    share([*meaning.PRACTICE, *meaning.LOCKED, *meaning.TRAPS, *meaning.STRANGERS], "rec")
    assert not meanings_by_google.missing, "run tools/record_evals.py"


def test_the_examples_and_their_vectors_belong_together():
    with open(understanding.VECTORS, encoding="utf-8") as handle:
        assert json.load(handle)["of"] == understanding.fingerprint(), "run tools/build_meanings.py"


# ---------------------------------------------------------------------------
# Small words that change everything
# ---------------------------------------------------------------------------

@pytest.mark.parametrize("said, tool", [
    ("from now sell maggi at 15", "change_price"),
    ("sell 15 maggi", "update_stock"),
    ("what if i sell maggi at 15", None),
    ("should i order 50 maggi", None),
    ("did 20 maggi come in", None),
])
def test_only_an_order_opens_a_card(facts, said, tool):
    pending = talk(facts, said, session=f"card {said}")[-1].get("pending_action") or {}
    assert (pending.get("tool") or None) == tool


def test_who_owes_whom_is_kept_apart(facts):
    mine = talk(facts, "which people have to give me money", session="in")[-1]["generation"]
    theirs = talk(facts, "whom do i have to pay", session="out")[-1]["generation"]
    assert "Sharma Traders" in mine
    assert "Sharma Traders" not in theirs


def test_a_word_said_clearly_is_not_a_product(facts):
    assert not hearing.listen("meri dukaan mein kitne tarah ke saman hain", facts).names
    assert not hearing.listen("gupta ko bolo paise de", facts).names
    # Said badly, a product still is one.
    assert hearing.listen("tour dal ka rate", facts).names[0].product.name.startswith("Toor Dal")


# ---------------------------------------------------------------------------
# "Did you mean one of these?"
# ---------------------------------------------------------------------------

ASKS = "mujhe kya karna chahiye dukaan ke liye"


@pytest.mark.parametrize("pick", ["pehla wala", "1", "first one", "Dhanda kaise badhaun"])
def test_an_answer_picks_from_the_list(facts, pick):
    first, second = talk(facts, ASKS, pick, session=f"pick {pick}")
    assert "1." in first["generation"] and len(first["suggestions"]) >= 2
    assert "Fortune" in second["generation"]


def test_what_was_picked_is_remembered_for_next_time(facts):
    talk(facts, ASKS, "pehla", session="learn a")
    again = talk(facts, ASKS, session="learn b")[-1]
    assert "Fortune" in again["generation"]
    assert again["understood"]["by"] == "learned"


def test_another_question_is_not_taken_as_a_pick(facts):
    last = talk(facts, ASKS, "maggi kitna hai", session="moved on")[-1]
    assert "48" in last["generation"]
    assert not comprehend.learned("default")


def test_the_first_one_of_nothing_is_not_a_guess(facts):
    assert not talk(facts, "pehla wala", session="nothing open")[-1].get("choosing")


def test_the_choices_are_said_aloud_too(facts):
    hindi = talk(facts, ASKS, session="aloud")[-1]
    assert hindi["speech"]["text"].endswith("धंधा कैसे बढ़ाऊं, क्या मंगवाना है, या दुकान का हाल?")
    assert hindi["expects_reply"]
    english = talk(facts, "my shelves are looking empty, which ones", session="aloud en")[-1]["speech"]
    assert english["text"].startswith("Did you mean: what is low, ")


def test_every_hindi_choice_can_be_spoken():
    left = {w for _, hindi in understanding._SHOWN.values() for w in voice_text.unwritten(hindi[:1].lower() + hindi[1:])}
    assert left <= {"p", "c", "g", "n"}, left


def test_only_so_much_is_remembered():
    for n in range(comprehend.MOST_LEARNED + 20):
        comprehend.learn("busy", f"way of saying {chr(97 + n % 26)}{chr(97 + n // 26)}", "low")
    assert len(comprehend.learned("busy")) == comprehend.MOST_LEARNED


# ---------------------------------------------------------------------------
# When something is slow, down, or switched off
# ---------------------------------------------------------------------------

def test_google_failing_is_noticed_and_left_alone():
    asked = []

    def broken(text):
        asked.append(text)
        raise TimeoutError("slow")

    embedder.set_embedder(broken)
    for n in range(3):
        assert embedder.vector(f"question {n}") is None
    assert len(asked) == 3
    embedder._stand_in = None
    assert embedder._resting_until > time.monotonic()


def test_a_question_is_answered_while_google_is_failing(facts):
    def broken(text):
        raise TimeoutError("slow")

    embedder.set_embedder(broken)
    assert "48" in talk(facts, "maggi kitna hai", session="down")[-1]["generation"]


def test_a_sentence_is_only_asked_about_once():
    asked = []
    embedder.set_embedder(lambda text: asked.append(text) or [1.0] * embedder.SIZE)
    embedder.vector("Kya kam hai")
    embedder.vector("  kya KAM hai ")
    assert len(asked) == 1


def test_a_fault_in_understanding_never_costs_the_answer(facts, monkeypatch):
    monkeypatch.setattr(understanding, "read", lambda *a, **k: 1 / 0)
    assert "48" in talk(facts, "maggi kitna hai", session="fault")[-1]["generation"]


def test_it_can_be_switched_off(facts, monkeypatch):
    monkeypatch.setenv("MEANINGS", "off")
    state = talk(facts, "which product is flying off the shelf", session="off")[-1]
    assert not state.get("understood")


# ---------------------------------------------------------------------------
# The model, asked when nearness cannot decide
# ---------------------------------------------------------------------------

class Model:
    def __init__(self, says):
        self.says = says
        self.asked = 0

    async def ainvoke(self, messages):
        self.asked += 1
        if isinstance(self.says, Exception):
            raise self.says
        return type("Reply", (), {"content": self.says, "usage_metadata": None})()


@pytest.mark.parametrize("says, expected", [
    ('{"id": "grow", "sure": true}', "grow"),
    ('{"id": "grow", "sure": false}', None),
    ('{"id": "delete_everything", "sure": true}', None),
    ("I think they want to grow", None),
    (RuntimeError("403"), None),
])
def test_the_model_may_only_choose_from_the_list(facts, monkeypatch, says, expected):
    model = Model(says)
    monkeypatch.setattr(llm_factory, "get_llm", lambda *a, **k: model)
    sentence = understanding.lift(ASKS, hearing.listen(ASKS, facts), facts)
    decided = asyncio.run(comprehend._decide(sentence))
    assert model.asked == 1
    assert (decided.meaning if decided else None) == expected


def test_a_model_that_keeps_failing_is_left_alone():
    for _ in range(llm_factory.GIVE_UP_AFTER):
        llm_factory.failed(RuntimeError("403 billing"))
    assert llm_factory.resting()
    assert llm_factory.get_llm(llm_factory.ROUTER) is None
    assert llm_factory.health()["answering"] is False
    llm_factory.worked()
    assert not llm_factory.resting()


# ---------------------------------------------------------------------------
# Who may see what
# ---------------------------------------------------------------------------

def test_bills_to_pay_need_permission(facts):
    assert "View Invoices" in str(replies.payable(facts, False, False))
    assert "View Invoices" not in str(replies.payable(facts, False, True))
