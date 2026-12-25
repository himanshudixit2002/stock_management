"""Asks the real model what shop owners mean in the setup talk, and grades it.

    AI_REAL=1 venv/bin/python -m evals.setup_talk              # every line once, about 40 rupees
    AI_REAL=1 venv/bin/python -m evals.setup_talk --only gst   # lines that ask or want "gst..."
    AI_REAL=1 venv/bin/python -m evals.setup_talk --times 3    # is it the same every time?

Not a unit test: it needs a Google login (or GEMINI_API_KEY) and costs money, so
nothing runs it by itself, and without ``AI_REAL=1`` it does not start. Run it after the prompt in ``workspace_setup.py``, the
list of settings or the model has changed. Nothing is written and no shop is read.

``setup_talk_lines.json`` holds lines the way owners type them. ``want`` is what a
careful helper would write down, ``never`` the opposite, or what the line tempts a
reader into, and ``reply`` what the words of an answer must do; those are printed to
be read, for no rule can grade them. The app reads the plain ones by itself and asks
the server only for the rest, so the marks here are lower than what an owner sees.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import re
import sys
from typing import Any, Dict, List, Tuple

import practice
import workspace_setup

import model

LINES = os.path.join(os.path.dirname(__file__), "setup_talk_lines.json")


def _plain(value: Any) -> str:
    text = ", ".join(map(str, value)) if isinstance(value, list) else str(value)
    number = re.fullmatch(r"\s*(\d+)(?:\.0+)?\s*(?:%|days?|left|days before)?\s*", text)
    return number.group(1) if number else re.sub(r"[^\w]+", "", text.lower())


def _same(a: Any, b: Any) -> bool:
    x, y = _plain(a), _plain(b)
    return x == y or (min(len(x), len(y)) > 4 and (x in y or y in x))


def grade(line: Dict[str, Any], got: Dict[str, Any]) -> Tuple[str, Dict[str, Any]]:
    """right, missed, wrong or opposite, and what was understood."""
    found = {c["id"]: c["value"] for c in [*got["maybe"], *got["changes"]]}
    if got["answer"] is not None:
        found[line["asking"]] = got["answer"]
    want, fine, never = (line.get(key, {}) for key in ("want", "also_fine", "never"))
    if any(key in found and _same(found[key], value) for key, value in never.items()):
        return "opposite", found
    # "No limit" is a no to nothing; a list may come in other words.
    if any(key in found and _plain(value) in ("true", "false") and not _same(found[key], value) for key, value in want.items()):
        return "opposite", found
    if any(key not in want and key not in fine for key in found):
        return "wrong", found
    # GST at 12% says that there is GST.
    return ("right" if all(key in found for key in want) else "missed"), found


async def _ask(line: Dict[str, Any], gate: asyncio.Semaphore) -> Dict[str, Any]:
    async with gate:
        try:
            return await workspace_setup.chat(
                line["line"],
                asking=line.get("asking", ""),
                on=["billing", *line.get("on", [])],
                history=[{"mine": True, "text": text} for text in line.get("before", [])],
            )
        except workspace_setup.SetupError as exc:
            return {"error": exc.code}


async def run(lines: List[Dict[str, Any]], times: int) -> int:
    gate = asyncio.Semaphore(4)
    jobs = [(line, _ask(line, gate)) for line in lines for _ in range(times)]
    answers = await asyncio.gather(*(job for _, job in jobs))
    marks: Dict[str, int] = {}
    for (line, _), got in zip(jobs, answers):
        mark, found = ("no answer", got) if "error" in got else grade(line, got)
        marks[mark] = marks.get(mark, 0) + 1
        if mark != "right" or line.get("reply"):
            print(f'{mark:9} {line.get("asking", "-"):22} "{line["line"]}"')
            if mark != "right":
                print(f'          want {line.get("want", {})}  got {found}')
            if got.get("reply"):
                print(f'          Nova: {got["reply"]}')
            if line.get("reply"):
                print(f'          must: {line["reply"]}')
    used = model.usage.totals()
    print(f"\n{marks} of {len(jobs)}; {used['input_tokens']} tokens in, {used['output_tokens']} out")
    return 1 if marks.get("opposite", 0) * 50 > len(jobs) or marks.get("right", 0) * 100 < 88 * len(jobs) else 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--only", default="", help="settings whose id begins with this")
    parser.add_argument("--times", type=int, default=1)
    args = parser.parse_args()
    if not practice.real_is_allowed():
        print("This asks Google's paid model, about 40 rupees for every line once. If the owner agreed to that, put AI_REAL=1 in front.")
        return 2
    # The other checks in this folder run without a model. This one is about it. Not above, where a test that only
    # reads this file would lose it too.
    os.environ.pop("OFFLINE_MODE", None)
    with open(LINES, encoding="utf-8") as handle:
        lines = json.load(handle)
    about = lambda line: [line.get("asking", ""), *line.get("want", {})]  # noqa: E731
    return asyncio.run(run([x for x in lines if any(key.startswith(args.only) for key in about(x))], args.times))


if __name__ == "__main__":
    sys.exit(main())
