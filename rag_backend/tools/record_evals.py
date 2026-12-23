#!/usr/bin/env python3
"""Keeps Google's real vectors for every sentence in evals/meaning.py.

Run after adding a sentence there, or after changing how names are lifted out:

    venv/bin/python tools/record_evals.py
"""

from __future__ import annotations

import os
import sys
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
sys.path.insert(0, os.path.dirname(__file__))
os.environ["OFFLINE_MODE"] = "1"

import build_meanings  # noqa: E402
import hearing  # noqa: E402
import understanding  # noqa: E402
from evals import kirana, meaning, recorded, speech  # noqa: E402


def main() -> int:
    build_meanings._signed_in()
    facts = speech.seed()
    book = recorded.Recorded()
    book.recording = True
    wanted = set()
    some = facts.products[0]
    for case in [*meaning.PRACTICE, *meaning.LOCKED, *meaning.TRAPS, *meaning.STRANGERS, *kirana.CASES, *kirana.HELD_OUT]:
        for turn in case.turns:
            said = turn if isinstance(turn, str) else turn[0]
            heard = hearing.listen(said, facts)
            first = understanding.lift(heard.said, heard, facts)
            wanted.update(understanding.asked_as(s) for s in understanding.variants(first, heard, facts, some))
    wanted = sorted(w for w in {" ".join(w.lower().split())[:300] for w in wanted} if w and w not in book.known)
    with ThreadPoolExecutor(16) as pool:
        list(pool.map(book, wanted))
    book.save()
    print(f"{len(wanted)} new, {len(book.known)} kept")
    return 0


if __name__ == "__main__":
    sys.exit(main())
