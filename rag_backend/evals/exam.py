"""Does Nova understand, and do the right thing?

    python -m evals.exam                      every set, from recorded replies: free, no network
    python -m evals.exam traps strangers      only these
    AI_REAL=1 python -m evals.exam --live fresh   costs money: ask Google's real model, and record what it says
    python -m evals.exam --failures           with what went wrong
    python -m evals.exam --at-least 99        fails below 99 in 100, or when a line was never recorded

What the model said to a line is kept in ``replies.json``, by the line and what was on
the screen. So everything around the model can be tried again for nothing. A line
without a recording is asked again with ``--live``; do that after changing the prompt.
"""

from __future__ import annotations

import asyncio
import collections
import json
import os
import re
import sys
import time
from typing import Any, Dict, List, Sequence, Tuple

os.environ.setdefault("OFFLINE_MODE", "1")

import model
import nova
import phrases
import practice
from evals import kirana, meaning, medical
from evals.judge import judge
from evals.kirana import Case
from testkit import seed

FILE = os.path.join(os.path.dirname(__file__), "replies.json")
SETS: Dict[str, Sequence[Case]] = {
    "kirana": kirana.CASES, "held_out": kirana.HELD_OUT, "fresh": kirana.FRESH, "fresh_2": kirana.FRESH_2,
    "practice": meaning.PRACTICE, "locked": meaning.LOCKED, "traps": meaning.TRAPS, "strangers": meaning.STRANGERS,
    "medical": medical.CASES, "comparing": kirana.COMPARING,
}
AT_ONCE = 5


def key_of(purpose: str, parts: Sequence[Dict[str, Any]]) -> str:
    """What a recording is kept under: the line and what it was said after."""
    text = "".join(str(p.get("text") or "") for p in parts)
    kept = [m for name in ("LAST", "ON THE SCREEN", "THEIR LINE", "THEIR QUESTION") for m in re.findall(rf"^{name}: .*$", text, re.MULTILINE)]
    return f"{purpose} | " + " | ".join(kept or [text[:300]])


class Recorder:
    """Stands in for the model with what it said before, or listens in while it speaks."""

    def __init__(self) -> None:
        self.kept: Dict[str, str] = {}
        self.missing: List[str] = []
        if os.path.exists(FILE):
            with open(FILE, encoding="utf-8") as handle:
                self.kept = json.load(handle)

    def replay(self) -> None:
        def answer(purpose: str, system: str, parts: List[Dict[str, Any]], schema: Any) -> str:
            key = key_of(purpose, parts)
            if key not in self.kept:
                self.missing.append(key)
                raise model.ModelError("unavailable", "not recorded")
            return self.kept[key]

        model.stand_in(answer)
        # One line nobody recorded must not silence the rest.
        model.GIVE_UP_AFTER = 10**9

    def listen(self) -> None:
        ask, stream = model.ask_async, model.stream

        async def asked(purpose: str, system: str, parts: Any, **how: Any) -> str:
            text = await ask(purpose, system, parts, **how)
            self.kept[key_of(purpose, parts)] = text
            return text

        async def streamed(purpose: str, system: str, parts: Any, **how: Any) -> Any:
            said = ""
            async for words in stream(purpose, system, parts, **how):
                said += words
                yield words
            self.kept[key_of(purpose, parts)] = said

        model.ask_async, model.stream = asked, streamed  # type: ignore[assignment]

    def save(self) -> None:
        with open(FILE, "w", encoding="utf-8") as handle:
            json.dump(dict(sorted(self.kept.items())), handle, ensure_ascii=False, indent=0)
            handle.write("\n")


def shop(company_id: str, name: str = "") -> Any:
    """The shop a set is asked about."""
    if name == "medical":
        return medical.shop(company_id)
    return seed([dict(p) for p in kirana.PRODUCTS], company_id=company_id, invoices=kirana.INVOICES, customers=kirana.CUSTOMERS, transactions=kirana.TRANSACTIONS)


async def talk(case: Case, session: str, company_id: str) -> List[Dict[str, Any]]:
    from facts import fact_store

    before: List[Tuple[bool, str]] = []
    replies = []
    for turn in case.turns:
        heard = [turn] if isinstance(turn, str) else list(turn)
        reply = await nova.turn(nova.Line(heard[0], company_id, session, {"*"}, heard[1:], app_can=True, before=before), fact_store.get(company_id))
        replies.append(reply)
        before = [*before, (True, heard[0]), (False, reply["answer"])]
    return replies


async def run(name: str, cases: Sequence[Case]) -> List[Dict[str, Any]]:
    from facts import fact_store

    usual, marks = (medical.COMPANY, medical.judge) if name == "medical" else (kirana.COMPANY, judge)
    shop(usual, name)
    gate = asyncio.Semaphore(AT_ONCE)

    async def one(at: int, case: Case) -> Dict[str, Any]:
        async with gate:
            # A talk that ends in a yes changes the shop, so it gets a shop of its own.
            company = usual
            if "done" in case.want:
                company = f"{usual}_{name}_{at}"
                shop(company, name)
            began = time.perf_counter()
            try:
                replies = await talk(case, f"{name}{at}", company)
                wrong = marks(case, replies, fact_store.get(company, force="done" in case.want))
                said, calls = replies[-1]["answer"], sum(r["model_calls"] for r in replies)
            except Exception as exc:  # falling over is not understanding either
                wrong, said, calls = [f"crashed: {exc!r}"], "", 0
            return {"case": case, "wrong": wrong, "said": " ".join(said.split())[:200], "calls": calls, "ms": (time.perf_counter() - began) * 1000 / len(case.turns)}

    return list(await asyncio.gather(*(one(at, case) for at, case in enumerate(cases))))


def report(name: str, rows: List[Dict[str, Any]], failures: bool) -> int:
    good = sum(not r["wrong"] for r in rows)
    print(f"{name:10} {good}/{len(rows)}  {good / len(rows) * 100:.0f}%   asked the model for {sum(r['calls'] > 0 for r in rows)}")
    groups: Dict[str, List[bool]] = collections.defaultdict(list)
    for r in rows:
        groups[r["case"].group].append(not r["wrong"])
    short = {g: f"{sum(v)}/{len(v)}" for g, v in groups.items() if not all(v)}
    if short:
        print("           not all right:", short)
    if failures:
        for r in rows:
            if r["wrong"]:
                print(f"  x [{r['case'].group}] {' > '.join(str(t) for t in r['case'].turns)}\n      {'; '.join(r['wrong'])}\n      said: {r['said']}")
    return good


def main(argv: Sequence[str], live: Any = None) -> int:
    names = [a for a in argv if a in SETS] or list(SETS)
    recorder = Recorder()
    if "--live" in argv and not practice.real_is_allowed():
        print("--live asks Google's paid model, about 100 rupees for every set. If the owner agreed to that: AI_REAL=1 python -m evals.exam --live")
        return 2
    if "--live" in argv:
        if live is not None:
            live(model)
        recorder.listen()
    else:
        recorder.replay()
    right = asked = 0
    for name in names:
        phrases.forget()
        rows = asyncio.run(run(name, SETS[name]))
        right, asked = right + report(name, rows, "--failures" in argv), asked + len(rows)
    if "--live" in argv:
        recorder.save()
        used = model.usage.totals()
        print(f"{used['calls']} calls, about ${used['input_tokens'] * 0.3e-6 + used['output_tokens'] * 2.5e-6:.3f}")
    elif recorder.missing:
        print(f"{len(set(recorder.missing))} lines are not recorded; run with --live")
    percent = right / max(1, asked) * 100
    print(f"all        {right}/{asked}  {percent:.1f}%")
    enough = next((float(b) for a, b in zip(argv, [*argv[1:], ""]) if a == "--at-least"), 100.0)
    return 0 if percent >= enough and not recorder.missing else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
