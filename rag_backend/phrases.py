"""Sentences whose meaning is known, so that nobody has to be asked.

* **Written down** in ``phrases.json``: what the app's own buttons send, and what
  every shop asks each day. Some have a gap: "{p} kitna hai", "{c} ne {n} diye". A gap
  only takes what it is for: a product (p), customer (c), category (g) or supplier (s) of
  this shop, word for word or as it sounds, one number (n), or things with how many (l:
  "2 maggi and 3 salt"). Those marked "alone" ("add karo") lean on
  what was said before, so they only count when nothing was.
* **Learnt**: a line the model has read, for the next person who says it. Only
  questions, and only when they hold no name and no number.

A line that is only nearly one of these is read afresh: "who owes me" and "whom do I
owe" are one word apart.
"""

from __future__ import annotations

import copy
import json
import os
import re
import threading
from collections import OrderedDict
from typing import Any, Dict, Iterator, List, Optional, Sequence, Tuple, Union

import asks
import hearing
from asks import Ask
from facts import InventoryFacts
from names import SURE, names_for
from spoken_numbers import spoken_numbers

_FILE = os.path.join(os.path.dirname(__file__), "phrases.json")
MOST_LEARNT = 4000
# What a line can ask for and still mean the same in every shop.
_ONLY = {"do", "about", "when", "days", "per", "rank", "top", "late"}
_GAP = re.compile(r"\{([pcgsnl])\}")

_lock = threading.Lock()
_learnt: "OrderedDict[str, List[Ask]]" = OrderedDict()


def _words(line: str) -> List[str]:
    """The words of [line], whether a long a was typed twice or not: "aa gaye" is "a gaye".

    "Kaam" stays: what work there is, is not what is low ("kam")."""
    return [w if w == "kaam" else re.sub("aa+", "a", w) for w in hearing.words(line)]


def _plain(line: str) -> str:
    return " ".join(_words(line))


_Forms = Dict[str, List[Dict[str, Any]]]
# Words that have to be there, and the letter of a gap between them.
_Pieces = List[Union[List[str], str]]


def _load() -> Tuple[_Forms, _Forms, List[Tuple[_Pieces, List[Dict[str, Any]]]]]:
    with open(_FILE, encoding="utf-8") as handle:
        stored = json.load(handle)
    whole: Dict[str, List[Dict[str, Any]]] = {}
    alone: Dict[str, List[Dict[str, Any]]] = {}
    gaps: List[Tuple[_Pieces, List[Dict[str, Any]]]] = []
    for row in stored:
        for line in row["lines"]:
            if not _GAP.search(line):
                (alone if row.get("alone") else whole)[_plain(line)] = row["asks"]
                continue
            pieces: _Pieces = [x if at % 2 else _words(x) for at, x in enumerate(_GAP.split(line))]
            gaps.append(([p for p in pieces if p], row["asks"]))
    return whole, alone, gaps


def _ways(pieces: _Pieces, words: List[str]) -> Iterator[List[Tuple[str, str]]]:
    """Every way [words] can stand in [pieces]: (gap, what is in it), in order."""
    if not pieces:
        if not words:
            yield []
        return
    head, rest = pieces[0], pieces[1:]
    if isinstance(head, list):
        if words[: len(head)] == head:
            yield from _ways(rest, words[len(head):])
        return
    for n in range(1, len(words) + 1):
        for more in _ways(rest, words[n:]):
            yield [(head, " ".join(words[:n])), *more]


_WHOLE, _ALONE, _GAPS = _load()


def forget() -> None:
    """For tests."""
    with _lock:
        _learnt.clear()


def _fills(gap: str, said: str, facts: InventoryFacts, only_look: bool = False) -> Any:
    """What [said] is in a gap, or None when it is not something for it.

    A name that fits two people is good enough for a question about them, never for money."""
    if gap == "n":
        numbers = spoken_numbers(said)
        words = said.split()
        # "20 30" and "20 dove" are not one number, and "500 20" is a strength and a count. So is
        # "500 pachees", while "2 sau pachees" is one.
        alone = len(words) <= 4 and sum(w[0].isdigit() for w in words) < 2 and all(w.replace(".", "", 1).isdigit() or spoken_numbers(w) or w in _TIMES for w in words)
        alone = alone and not any(w[0].isdigit() and after not in _TIMES for w, after in zip(words, words[1:]))
        return numbers.pop() if len(numbers) == 1 and alone else None
    names = names_for(facts)
    if gap == "l":
        return _things(said, facts)
    if gap in _KINDS:
        name, several = names.one(_KINDS[gap], said)
        if several and only_look and all(names.surely(n, said) for n in several):
            return said
        return name if name and names.surely(name, said) else None
    found = names.find(said)
    if any(w.isdigit() for w in said.split()) and not names.is_product(said):
        return None                              # "maggi 20" is a name and a number
    if not names.covers(said, found.products, SURE):
        return None                              # it only sounds like it: "cheeni" is no "chana"
    return found.products[0].name if found.status == "one" else said


_KINDS = {"c": "customer", "g": "category", "s": "supplier"}
_TIMES = {"sau", "hazaar", "hazar", "hundred", "thousand", "lakh", "darjan", "dozen"}


def _things(said: str, facts: InventoryFacts) -> Optional[List[Dict[str, Any]]]:
    """"2 maggi and 3 salt", when each is one product and one number."""
    out = []
    for part in re.split(r" (?:and|aur) ", said):
        count, _, name = part.partition(" ")
        product = _fills("p", name, facts) if count.isdigit() and name else None
        if product is None or names_for(facts).find(product).status != "one":
            return None
        out.append({"name": product, "qty": int(count)})
    return out


def _filled(form: Any, found: Dict[str, Any]) -> Any:
    if isinstance(form, str) and _GAP.fullmatch(form):
        return found[form[1]]
    if isinstance(form, dict):
        return {k: _filled(v, found) for k, v in form.items()}
    return [_filled(v, found) for v in form] if isinstance(form, list) else form


def known(line: str, facts: InventoryFacts, in_talk: bool) -> Optional[List[Ask]]:
    """What [line] stands for, or None. [in_talk]: it may lean on what was said before."""
    said = _plain(line)
    # "20 maggi aa gaye?" asks whether they came.
    only_look = line.rstrip().endswith(("?", "？"))
    if said in _WHOLE:
        return [asks.ask_from(a) for a in _WHOLE[said]]
    if not in_talk and said in _ALONE:
        return [asks.ask_from(a) for a in _ALONE[said]]
    if not in_talk:
        with _lock:
            if said in _learnt:
                _learnt.move_to_end(said)
                return copy.deepcopy(_learnt[said])
    words = said.split()
    if len(words) > 20:
        return None
    there = set(words)
    for pieces, form in _GAPS:
        looks = all(a["do"] == asks.LOOK for a in form)
        if only_look and not looks or any(isinstance(p, list) and not there.issuperset(p) for p in pieces):
            continue
        for way in _ways(pieces, words):
            found = {gap: _fills(gap, text, facts, looks) for gap, text in way}
            if any(v is None for v in found.values()):
                continue
            order = [gap for gap, _ in way]
            if "p" in found and "n" in found and order.index("p") < order.index("n") and names_for(facts).number_in_name(found["p"], found["n"]):
                return None                      # "Dolo 650 add karo" says no count at all
            return [asks.ask_from(a) for a in _filled(form, found)]
    return None


def remember(line: str, found: Sequence[Ask], facts: InventoryFacts) -> None:
    """Keep what [line] means, if it means the same in every shop."""
    said = _plain(line)
    if not 1 < len(said.split()) <= 20 or any(ch.isdigit() for ch in said) or spoken_numbers(said):
        return
    if any(ask.do != asks.LOOK or not ask.about or set(ask.to_dict()) - _ONLY for ask in found):
        return
    names = names_for(facts)
    if any(names.others(kind, line) for kind in ("customer", "supplier")) and any(names.one(kind, w)[0] for kind in ("customer", "supplier") for w in said.split() if len(w) > 3):
        return                                   # somebody is named in it
    with _lock:
        _learnt[said] = copy.deepcopy(list(found))
        while len(_learnt) > MOST_LEARNT:
            _learnt.popitem(last=False)
