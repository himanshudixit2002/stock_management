"""Trying things out without paying Google.

Every question, bill and photo costs money, and testing asks a lot of them. So there are
answers that cost nothing for every feature: what the real model said when it was recorded,
and made-up bills and shelves that go through the same checks as real ones.

* **A server run by hand always practises.** Only ``AI_REAL=1`` lets it ask Google. A key in
  ``.env`` or a login to Google Cloud is not enough, for these are there for other reasons.
* **The hosted server never does**, except for an app in debug (``flutter run``), which calls
  itself the device ``practice``. Anybody may say so: they only get answers that are made up.

What is made up says so: the supplier is "Practice Traders", an advice begins with "Practice
answer". Her voice only hums. Nothing of it is remembered for anybody else.
"""

from __future__ import annotations

import array
import base64
import hashlib
import json
import math
import os
import re
from contextvars import ContextVar
from datetime import datetime, timedelta, timezone
from functools import lru_cache
from typing import Any, Dict, Iterator, List, Optional, Sequence, Tuple

from rapidfuzz import fuzz, process

HOSTED = bool(os.environ.get("K_SERVICE") or os.environ.get("FLY_APP_NAME"))
# What an app in debug calls itself: lib/services/device_id.dart.
DEVICE = "practice"

_asked_for: ContextVar[bool] = ContextVar("practice", default=False)
_HERE = os.path.dirname(os.path.abspath(__file__))
Part = Dict[str, Any]


def real_is_allowed() -> bool:
    """Whether this server may ask Google at all."""
    return HOSTED or os.environ.get("AI_REAL") == "1"


def use(device: Any) -> None:
    """The rest of this request practises, if [device] is an app that is being tried out."""
    _asked_for.set(device == DEVICE)


def on() -> bool:
    return _asked_for.get() or not real_is_allowed()


# ---------------------------------------------------------------------------
# What is answered
# ---------------------------------------------------------------------------


def reply(purpose: str, parts: Sequence[Part]) -> Optional[str]:
    """What stands in for the model's words, or None when there is nothing for it."""
    make = _MAKERS.get(purpose)
    return make(parts) if make is not None else None


def size(parts: Sequence[Part]) -> int:
    """About how many tokens [parts] are."""
    return sum(560 * max(1, len(re.findall(rb"/Type\s*/Page\b", data))) if kind == "application/pdf" else 1200 for kind, data in _files(parts))


def _text(parts: Sequence[Part]) -> str:
    return "\n".join(str(p["text"]) for p in parts if p.get("text"))


def _files(parts: Sequence[Part]) -> List[Tuple[str, bytes]]:
    return [(p["inlineData"]["mimeType"], base64.b64decode(p["inlineData"]["data"])) for p in parts if "inlineData" in p]


def _mark(data: bytes) -> int:
    """The same number for the same file."""
    return int(hashlib.sha256(data).hexdigest()[:8], 16)


def _saved(name: str) -> Any:
    with open(os.path.join(_HERE, "evals", name), encoding="utf-8") as handle:
        return json.load(handle)


def _plain(line: str) -> str:
    return " ".join(re.findall(r"\w+", line.lower()))


# ---------------- a line to Nova ----------------


@lru_cache(maxsize=1)
def _lines() -> Tuple[Dict[str, str], Dict[str, str]]:
    """What the real model said: by the line and what was said before it, and by the line alone."""
    whole: Dict[str, str] = {}
    alone: Dict[str, str] = {}
    for key, said in _saved("replies.json").items():
        found = re.search(r'^reader \| (.*)THEIR LINE: "(.*)"$', key)
        if found:
            line = _plain(json.loads(f'"{found[2]}"'))
            whole[f"{found[1]}{line}"] = said
            if found[1] in {"", "LAST: [] | "}:
                alone[line] = said
    return whole, alone


def _reader(parts: Sequence[Part]) -> Optional[str]:
    text = _text(parts)
    line = re.search(r'^THEIR LINE: (".*")$', text, re.MULTILINE)
    if line is None:
        return None
    said = _plain(json.loads(line[1]))
    before = "".join(f"{m} | " for name in ("LAST", "ON THE SCREEN") for m in re.findall(rf"^{name}: .*$", text, re.MULTILINE))
    whole, alone = _lines()
    if before + said in whole or said in alone:
        return whole.get(before + said) or alone[said]
    # Nearly the same words, but never with another number in them.
    near = process.extractOne(said, list(alone), scorer=fuzz.ratio, score_cutoff=88)
    return alone[near[0]] if near and re.findall(r"\d+", near[0]) == re.findall(r"\d+", said) else None


def _advice(parts: Sequence[Part]) -> str:
    """The first of the figures it was given. They are the shop's own, so they are right."""
    figures = _text(parts).partition("FIGURES:\n")[2].partition("\n\nTHEIR QUESTION")[0].split("\n")
    return "Practice answer. " + " ".join(figures[:2])


def _help(parts: Sequence[Part]) -> str:
    import talk

    answer = talk.how_to_offline(_text(parts))
    page = next((a["open"] for a in answer.actions or []), "none")
    return f"PAGE: {page}\n{answer.text}"


# ---------------- a supplier's bill ----------------

_GOODS = [
    ("MAGGI NOODLES 70G", 24, 12.0), ("PARLE-G 100G", 48, 8.5), ("TATA SALT 1KG", 20, 24.0), ("FORTUNE OIL 1L", 12, 138.0),
    ("SURF EXCEL 500G", 10, 62.0), ("PRACTICE BISCUIT 50G", 36, 4.5), ("COLGATE 100G", 15, 51.0), ("RED LABEL TEA 250G", 8, 118.0),
]


def _bill(parts: Sequence[Part], first: bool = True) -> str:
    """Another bill for another photo. The first time its last row is left out, so that it is looked at again."""
    mark = _mark(b"".join(data for _, data in _files(parts)))
    goods = [_GOODS[(mark + n) % len(_GOODS)] for n in range(4)]
    rows = [{"n": name, "amount": round(qty * rate, 2), "qty": qty, "rate": rate, "unit": "PCS"} for name, qty, rate in goods]
    total = round(sum(r["amount"] for r in rows), 2)
    if first:
        rows.pop()
    today = datetime.now(timezone(timedelta(hours=5, minutes=30))).date().isoformat()
    return json.dumps({"cols": ["Item", "Qty", "Rate", "Amount"], "supplier": "Practice Traders", "number": f"PT-{mark % 10000}", "date": today, "total": total, "problem": "none", "rows": rows})


def _bill_names(parts: Sequence[Part]) -> str:
    """The product with nearly the same name, if the shop has one."""
    shop, _, bill = _text(parts).partition("\n\nBILL\n")
    listed = [line.split(". ", 1)[1].split(" | ")[0].lower() for line in shop.split("\n")[1:]]
    rows = []
    for line in bill.split("\n"):
        number, _, printed = line.partition(". ")
        found = process.extractOne(printed.split(" | ")[0].lower(), listed, scorer=fuzz.token_set_ratio, score_cutoff=75)
        rows.append({"row": int(number), "is": found[2] + 1 if found else 0, "sure": bool(found and found[1] >= 90), "or": 0})
    return json.dumps({"rows": rows})


# ---------------- a shelf ----------------

_PACKS = [
    ("Maggi Masala Noodles", "Maggi", "70 g", "Noodles", 14), ("Parle-G", "Parle", "100 g", "Biscuits", 10), ("Tata Salt", "Tata", "1 kg", "Salt", 28),
    ("Lux Soap", "Lux", "100 g", "Soap", 38), ("Good Day Cashew", "Britannia", "75 g", "Biscuits", 15), ("Clinic Plus Shampoo", "Clinic Plus", "80 ml", "Shampoo", 55),
    ("Vim Bar", "Vim", "200 g", "Cleaning", 20), ("Practice Namkeen", "Practice", "40 g", "Snacks", 10),
]


def _pack(at: int, photo: int, place: int) -> Dict[str, Any]:
    name, brand, pack, category, mrp = _PACKS[at % len(_PACKS)]
    left = 40 + 310 * place
    return {"i": photo, "n": name, "b": brand, "s": pack, "c": category, "u": "pcs", "box": [200, left, 800, left + 270], "v": 3 + place, "ok": "clear", "m": mrp, "mt": f"MRP Rs {mrp}.00"}


def _shelf(parts: Sequence[Part]) -> str:
    """Three packs for each photo. With a recording, a price and a count are said about the first one."""
    files = _files(parts)
    photos = [data for kind, data in files if kind.startswith("image/")]
    items = [_pack(_mark(data) + n, at, n) for at, data in enumerate(photos, start=1) for n in range(3)]
    context = json.loads(str(parts[0].get("text") or "{}"))
    heard = len(files) > len(photos) or bool(context.get("note"))
    if heard:
        items = items or [{**_pack(0, 0, 0), "i": 0}]
        items[0].update({"say": "दस रुपये, दो दर्जन", "said_price": 10, "said_count": 24, "said_cost": None})
    return json.dumps({"items": items, "problem": "" if items else "no_products", **({"heard": "Practice: ten rupees, two dozen"} if heard else {})}, ensure_ascii=False)


# ---------------- the setup talk ----------------


@lru_cache(maxsize=1)
def _setup_lines() -> Dict[Tuple[str, str], Dict[str, Any]]:
    return {(line.get("asking", ""), _plain(line["line"])): line.get("want", {}) for line in _saved("setup_talk_lines.json")}


def _value(text: Any) -> Any:
    return {"true": True, "false": False}.get(str(text).lower(), text)


def _setup(parts: Sequence[Part]) -> str:
    asked = json.loads(_text(parts))
    if "description" in asked:
        return _setup_plan(str(asked["description"]))
    asking = str((asked.get("asking") or {}).get("id") or "")
    want = _setup_lines().get((asking, _plain(str(asked.get("message") or ""))))
    if want is None:
        return json.dumps({"meaning": "", "answer": None, "changes": [], "show": [], "reply": "This is a practice run without the real AI. Please use the buttons."})
    return json.dumps({"meaning": "", "answer": _value(want[asking]) if asking in want else None, "changes": [{"id": k, "value": _value(v)} for k, v in want.items() if k != asking], "show": [], "reply": ""})


def _setup_plan(description: str) -> str:
    """The kind of business whose own words are used most, and what any shop needs."""
    from workspace_setup import BUSINESS_TYPES

    said = set(_plain(description).split())
    kind = max(BUSINESS_TYPES, key=lambda k: len(said & set(_plain(f"{k} {BUSINESS_TYPES[k]}").split())))
    return json.dumps({
        "business_type": kind, "business_label": kind.replace("_", " ").title(), "summary": "This is a practice plan, made without the real AI.", "details": {}, "tax_rate": None,
        "needs": ["billing", "counter", "credit"], "unsure": ["gst"], "categories": ["Practice goods", "Other"], "units": ["pcs", "kg"], "sizes": [], "locations": ["Shop"], "brands": [], "items": [], "settings": [],
    })


# ---------------- her voice ----------------


def hum(line: Sequence[Any]) -> Iterator[bytes]:
    """[line] hummed, a note for each syllable and a rest where she breathes. So words that light
    up, turns and pauses can be tried for nothing, and nobody takes it for her."""
    rate = 24_000

    def note(ms: int, loud: int, pitch: float) -> bytes:
        count = rate * ms // 1000
        wave = (math.sin(2 * math.pi * pitch * n / rate) * min(1.0, n / 240, (count - n) / 240) for n in range(count))
        return array.array("h", (int(loud * w) for w in wave)).tobytes()

    for word in line:
        for at in range(round(word.beats)):
            yield note(140, 5000, 220 - 12 * (at % 3)) + bytes(2 * rate * 20 // 1000)
        if word.rest:
            yield bytes(2 * rate * 280 // 1000)


_MAKERS = {
    "reader": _reader, "advice": _advice, "help": _help, "bill": _bill, "bill_again": lambda parts: _bill(parts, first=False), "bill_names": _bill_names,
    "shop_scan": _shelf, "shop_scan_again": lambda _: '{"items": []}', "setup": _setup,
}
