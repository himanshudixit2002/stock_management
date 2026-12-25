"""Does Nova understand what people say? A thousand lines, with what the real model said to each.

The model's replies were recorded, so this costs nothing and is the same every time. After a
change to the prompt they are recorded again: ``python -m evals.exam --live``.
"""

import asyncio

import phrases
import pytest
from evals import exam

# How many of each set were right on 25 December 2026. More is better, less is a step back.
RIGHT = {
    "kirana": 225, "held_out": 64, "fresh": 70, "fresh_2": 40, "practice": 146, "locked": 141, "traps": 21, "strangers": 129, "medical": 174, "comparing": 19,
}


@pytest.fixture(scope="module")
def results():
    """{set: [(line, what was wrong)]} of all of them. One run for every test here."""
    return {}


def sat(name, results):
    if name not in results:
        recorder = exam.Recorder()
        recorder.replay()
        phrases.forget()
        rows = asyncio.run(exam.run(name, exam.SETS[name]))
        results[name] = [(row["case"].turns, row["wrong"]) for row in rows], recorder.missing
    return results[name]


@pytest.mark.parametrize("name", exam.SETS)
def test_no_set_of_lines_is_understood_worse_than_before(name, results):
    rows, missing = sat(name, results)
    wrong = [f"{' > '.join(map(str, turns))}: {'; '.join(why)}" for turns, why in rows if why]
    assert not missing, "said to the model in another way than it was recorded: run evals.exam --live"
    assert len(rows) - len(wrong) >= RIGHT.get(name, len(rows)), "\n".join(wrong)


def test_ninety_nine_of_a_hundred_are_right(results):
    rows = [row for name in exam.SETS for row in sat(name, results)[0]]
    assert len(rows) > 1000 and sum(not why for _, why in rows) / len(rows) >= 0.99
