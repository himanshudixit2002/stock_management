"""Units, packs and sizes, as suppliers write them on a bill.

"2 BX", "5 DOZ", "15'S", "1x24", "100GM", "नग": a dozen ways to write each. Everything
here turns them into one, and says nothing where the bill says nothing.
"""

from __future__ import annotations

import re
from functools import lru_cache
from typing import Dict, FrozenSet, NamedTuple, Optional, Tuple

import hearing

_SAME: Dict[str, str] = {
    word: unit
    for unit, words in {
        "pcs": "pcs pc pce pces piece pieces no nos num number unit units ea each n u nag nug qty",
        "packet": "packet packets pkt pkts pket pouch pch pack packs pk pks",
        "box": "box boxes bx bxs peti petti dibba dabba",
        "case": "case cases cs cse csl carton cartons cartoon ctn ctns master",
        "crate": "crate crates crt crts",
        "bag": "bag bags bori sack sacks katta thaila",
        "bundle": "bundle bundles bdl bdls gaddi",
        "outer": "outer outers otr",
        "jar": "jar jars barni", "tray": "tray trays", "hanger": "hanger hangers", "ladi": "ladi",
        "dozen": "dozen dozens doz dz dzn darjan", "gross": "gross grs", "pair": "pair pairs pr prs jodi",
        "strip": "strip strips str stp strp patta", "tablet": "tablet tablets tab tabs", "capsule": "capsule capsules cap caps",
        "bottle": "bottle bottles btl btls bott botal", "can": "can cans tin tins", "tube": "tube tubes", "roll": "roll rolls rl",
        "kg": "kg kgs kilo kilos kilogram kilograms", "g": "g gm gms gram grams grm", "quintal": "quintal quintals qtl qntl", "ton": "ton tons mt",
        "l": "l lt ltr ltrs lit litre litres liter liters litar", "ml": "ml mls mili", "m": "m mtr mtrs meter meters metre metres", "ft": "ft feet foot",
    }.items()
    for word in words.split()
}
# What holds several of the thing that is sold.
PACKS = frozenset({"box", "case", "crate", "bag", "bundle", "outer", "jar", "tray", "hanger", "ladi"})
# One of the thing that is sold, whatever it is called.
SINGLES = frozenset({"pcs", "packet", "strip", "bottle", "can", "tube", "roll", "pair", ""})
# Sold one by one out of what a bill counts as one.
LOOSE = frozenset({"tablet", "capsule"})
FIXED = {"dozen": 12, "gross": 144}
_MEASURES = {"kg": ("g", 1000.0), "g": ("g", 1.0), "quintal": ("g", 100_000.0), "ton": ("g", 1_000_000.0), "l": ("ml", 1000.0), "ml": ("ml", 1.0)}


@lru_cache(maxsize=4000)
def unit_of(text: str) -> str:
    """The unit in one spelling: "BXS." and "पेटी" are "box". What is not known stays as it is."""
    word = re.sub(r"[^a-z]+", " ", hearing.latin(text or "").lower().replace(".", "")).strip()
    return _SAME.get(word) or _SAME.get(word.split(" ")[0], word)


def measured(said: str, base: str) -> Optional[float]:
    """How many [base] are in one [said], for weights and volumes: 1000 g in a kg."""
    a, b = _MEASURES.get(said), _MEASURES.get(base)
    return a[1] / b[1] if a and b and a[0] == b[0] else None


# ---------------------------------------------------------------------------
# Sizes
# ---------------------------------------------------------------------------

_KINDS: Dict[str, Tuple[str, float]] = {
    word: kind
    for words, kind in (
        ("kg kgs kilo kilos", ("g", 1000.0)), ("g gm gms gram grams grm", ("g", 1.0)),
        ("l lt ltr ltrs lit litre litres liter liters litar", ("ml", 1000.0)), ("ml mls mili", ("ml", 1.0)),
        ("w watt watts", ("w", 1.0)), ("mm", ("mm", 1.0)), ("cm", ("mm", 10.0)), ("inch inches", ("mm", 25.4)),
        # A strength or a number of pages is as often written without its unit.
        ("mg mcg pg pgs page pages p", ("", 1.0)),
    )
    for word in words.split()
}
_UNIT_WORDS = "|".join(sorted(_KINDS, key=len, reverse=True))
_SIZE = re.compile(rf"(?<![\d.])(\d+(?:\.\d+)?)\s*({_UNIT_WORDS})\b\.?")
_PRICE_TAG = re.compile(r"(?:\b(?:rs|mrp|inr)\b\.?|₹)\s*(\d+(?:\.\d+)?)(?:\s*/-)?|\b(\d+(?:\.\d+)?)\s*(?:/-|rs\b|rupees\b|rupaye\b|ru\b|wal[aei]\b)")
_FREE = re.compile(r"\b(?:free|scheme|sch|muft)\b")
_NUMBER = re.compile(r"(?<![\d.])\d+(?:\.\d+)?(?![\d.])")


class Name(NamedTuple):
    """What a name says, taken apart."""

    words: Tuple[str, ...]                       # without size and price
    sizes: FrozenSet[Tuple[str, float]]          # ("g", 250.0), ("ml", 1000.0); a bare number has no kind
    price: Optional[float]                       # the 10 of "10/-" or "Rs 10"


@lru_cache(maxsize=8000)
def name_of(text: str) -> Name:
    """ "KURKURE MM 85GM 20/-" is the words kurkure and mm, 85 g, and a price of 20."""
    plain = hearing.latin(text or "").lower().replace("&", " and ").replace("’", "'")
    plain = re.sub(r"(?<=\d),(?=\d{3}\b)", "", plain)
    plain = re.sub(r"\b[a-z](?=\d{2}\b)", " ", plain)          # the cap of a bulb: B22
    tag = _PRICE_TAG.search(plain)
    price = float(tag.group(1) or tag.group(2)) if tag else None
    plain = _FREE.sub(" ", _PRICE_TAG.sub(" ", plain))
    # How many are in a box is no size of the thing itself: "(25 pkt)", "70gx48".
    plain = re.sub(r"\(\s*\d+\s*[a-z]+\s*\)|(?<=[a-z])\s*[x×*]\s*\d+\b", lambda m: m.group() if _SIZE.search(m.group()) else " ", plain)
    sizes = {(_KINDS[unit][0], round(float(n) * _KINDS[unit][1], 3)) for n, unit in _SIZE.findall(plain)}
    plain = _SIZE.sub(" ", plain)
    sizes |= {("", float(n)) for n in _NUMBER.findall(plain)}
    return Name(tuple(w for w in re.findall(r"[a-z]+", plain) if w != "x"), frozenset(sizes), price)


def same_size(printed: FrozenSet[Tuple[str, float]], product: FrozenSet[Tuple[str, float]]) -> str:
    """ "same", "close" (45 g and 40 g), "other" (100 g and 200 g), or "" when there is nothing to compare."""
    verdict = ""
    for kind in {k for k, _ in printed} & {k for k, _ in product}:
        a, b = [v for k, v in printed if k == kind], [v for k, v in product if k == kind]
        apart = min(max(x, y) / min(x, y) if min(x, y) else 99.0 for x in a for y in b)
        if apart > (1.25 if kind else 1.0):
            return "other"
        verdict = "close" if apart > 1.03 or verdict == "close" else "same"
    if verdict:
        return verdict
    # "Good Day 75" on the bill, "75g" in the shop.
    bare = {v for k, v in printed if not k} & {v for _, v in product} or {v for k, v in product if not k} & {v for _, v in printed}
    return "same" if bare else ""


# ---------------------------------------------------------------------------
# How many are in one box
# ---------------------------------------------------------------------------

_TIMES = re.compile(rf"(\d{{1,4}})\s*[x×*]\s*(\d{{1,4}})(?![\d.]|\s*(?:{_UNIT_WORDS})\b)")
_FIRST = re.compile(r"\d{1,4}")
# "Maggi 70gx48" and "Tata Salt 1 kg (25 pkt)": told in the name.
_IN_NAME = re.compile(rf"\d\s*(?:{_UNIT_WORDS})\s*[x×*]\s*(\d{{1,4}})\b|\(\s*(\d{{1,4}})\s*(?!(?:{_UNIT_WORDS})\b)[a-z][^)]*\)")


@lru_cache(maxsize=4000)
def pack_counts(pack: str, name: str = "") -> Tuple[int, ...]:
    """How many are in one box: 24 for "1x24", "24's" or "Maggi 70gx48".

    "10x10" can be ten strips or a hundred of something, so all of it is given,
    the likeliest first. A size ("100 ml") is not a count.
    """
    text = hearing.latin(pack or "").lower().strip()
    pair = _TIMES.search(text)
    if pair:
        a, b = int(pair.group(1)), int(pair.group(2))
        return tuple(dict.fromkeys(n for n in ((b,) if a == 1 else (a,) if b == 1 else (a, a * b, b)) if n))
    if text and not _SIZE.match(text):
        one = _FIRST.search(text)
        if one and int(one.group()):
            return (int(one.group()),)
    told = _IN_NAME.search(hearing.latin(name or "").lower())
    return (int(told.group(1) or told.group(2)),) if told else ()
