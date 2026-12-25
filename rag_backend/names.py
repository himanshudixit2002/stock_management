"""Which of the shop's names somebody means.

A shop has hundreds of products and people say a part of a name, spelt by ear.
Two things are needed. ``near`` picks the few names a sentence could be about, to
be shown to the model with it. ``find`` turns one name back into products, and
says so when it could be several: that is a question to ask, never a guess.

It works by words, their sounds and how rare they are in this shop. "Amul" is in
nine names here and tells little; "butter" is in one.
"""

from __future__ import annotations

import math
import re
from collections import defaultdict
from dataclasses import dataclass, field
from typing import Any, Dict, Iterable, List, Optional, Sequence, Tuple

from rapidfuzz import process
from rapidfuzz.distance import Indel

import hearing
from facts import InventoryFacts, ProductFact

# With this few products the model is simply shown all of them.
SHOW_ALL = 40
MOST_SHOWN = 28
ALIKE = 0.78
# Alike enough to do without a model: only spellings of the very same sound.
SURE = 0.93
# In the names of half of all shops, so these say nothing about which one is meant.
_ANY_SHOP = frozenset(
    "agencies agency and bakery bazaar bhandar bros brothers centre center clinic co company corner cold dairy departmental distributor distributors dr drinks "
    "electricals electronics enterprise enterprises fancy foods garments general hardware home hospital hotel house jewellers kendra kirana ltd mart medical "
    "medicals medicos mills mobile nursing pharma pharmacy provision provisions pvt restaurant shop shree shri sons sree sri stationery store stores super "
    "supermarket sweets textiles the trader traders trading variety wholesale wholesalers".split()
)
# Said in every sentence, so never enough to mean a product by.
_SMALL = frozenset(
    "a an and add at ab aaj all any are aur bhi buy by do de den di dena diya diye check for from gaya gaye gayi get give go hai hain has have "
    "hi ho hua hue how i in is isi it ja jo ka kab kam kar karo ke ki kitna kitne kitni ko kya le lo low me mein more much my na nahi ne new no "
    "not of ok on one or order out pack packet pcs pe piece pieces please price rate sab sale se sell show so stock the to today total us wala "
    "wale wali was we what which who will with ya ye yeh you".split()
)


@dataclass
class Found:
    """``one``, ``several`` (ask which), ``maybe`` (it only sounds like these: ask whether) or ``none``."""

    status: str
    products: List[ProductFact] = field(default_factory=list)


def _one_of_many(name: str) -> str:
    return re.sub(r"(?<=[^s])s$", "", name)


class Index:
    """Names by their words, for one kind of thing."""

    def __init__(self, names: Sequence[str], people: bool = False):
        self.names = list(names)
        # Kiran is not Verma *Kirana*, and Ram is not Ramesh: money goes by these names.
        self.people = people
        self.words = [hearing.words(n) for n in names]
        self.where: Dict[str, List[int]] = defaultdict(list)
        for at, said in enumerate(self.words):
            for w in set(said):
                self.where[w].append(at)
        self.known = list(self.where)
        self.sounds = [hearing.sound(w) for w in self.known]
        total = len(names) or 1
        self.weight = {w: math.log(1 + total / len(ats)) + 0.3 for w, ats in self.where.items()}
        self.usual = math.log(1 + total)

    def like(self, word: str) -> Dict[str, float]:
        """The words in here that [word] could be, with how sure that is."""
        found = {word: 1.0} if word in self.where else {}
        if word.isdigit():
            # 500 is not 50. A number that is part of one word ("70g") still counts.
            found.update({w: 0.9 for w in self.known if w != word and w[:len(word)] == word and not w[len(word):len(word) + 1].isdigit()})
            return found
        if self.people and word in _ANY_SHOP:
            return found
        if len(word) >= 3 and not self.people:
            found.update({w: 0.92 for w in self.known if w.startswith(word) and w not in found})
        if len(word) >= 2:
            heard = hearing.sound(word)
            for _, _, at in process.extract(heard, self.sounds, scorer=Indel.normalized_similarity, score_cutoff=0.5, limit=10):
                other = self.known[at]
                alike = hearing.alike(word, other)
                if self.people and (other in _ANY_SHOP or alike < 0.86):
                    continue
                if alike >= ALIKE and not other.isdigit():
                    found[other] = max(found.get(other, 0.0), alike * 0.95)
        return found

    def scores(self, said: Sequence[str]) -> Dict[int, float]:
        """{name: how much of what was said is in it}, 0 to 1."""
        whole = 0.0
        got: Dict[int, float] = defaultdict(float)
        for word in said:
            like = self.like(word)
            weight = max((self.weight[w] for w in like), default=self.usual)
            whole += weight
            best: Dict[int, float] = {}
            for w, sure in like.items():
                for at in self.where[w]:
                    best[at] = max(best.get(at, 0.0), sure)
            for at, sure in best.items():
                got[at] += weight * sure
        return {at: score / whole for at, score in got.items()} if whole else {}


class Names:
    """Every name one shop uses."""

    def __init__(self, facts: InventoryFacts):
        self.facts = facts
        self.products = Index([f"{p.name} {p.brand}".strip() for p in facts.products])
        self.kinds = {
            "customer": Index(facts.customer_names, people=True),
            "supplier": Index(facts.supplier_names, people=True),
            "category": Index(facts.category_names),
            "place": Index(facts.known_locations),
        }
        # "Biscuit" is every biscuit, also the one that is called Good Day.
        self._groups: Dict[str, List[ProductFact]] = defaultdict(list)
        for p in facts.products:
            self._groups[_one_of_many(hearing.plain(p.category))].append(p)
        self._exact: Dict[str, List[ProductFact]] = defaultdict(list)
        for p in facts.products:
            self._exact[hearing.plain(p.name)].append(p)

    def is_product(self, name: str) -> bool:
        """Whether something here is called exactly that."""
        return hearing.plain(name) in self._exact

    def covers(self, said: str, products: Sequence[ProductFact], sure: float = ALIKE) -> bool:
        """Whether [said] is the name of [products] and nothing more: "amul", not "amul 5 add karo"."""
        words = hearing.words(said)
        return bool(words) and bool(products) and all(
            any(hearing.alike(w, k) >= sure or len(w) > 2 and k.startswith(w) for k in known)
            for known in (hearing.words(f"{p.name} {p.brand}") for p in products) for w in words
        )

    # ---------------- for the model ----------------

    def near(self, line: str, also: Iterable[str] = ()) -> List[str]:
        """Product names [line] may be about, the likeliest first, then what sells."""
        rows = self.facts.products
        if len(rows) <= SHOW_ALL:
            return [p.name for p in rows]
        scores: Dict[int, float] = defaultdict(float)
        for piece in _pieces(line):
            for w, sure in self.products.like(piece).items():
                worth = sure * self.products.weight[w] * (1.0 if len(piece) > 2 else 0.4)
                for at in self.products.where[w]:
                    scores[at] += worth
        order = sorted(scores, key=lambda at: (-scores[at], len(rows[at].name)))[:MOST_SHOWN]
        shown = [*also, *(rows[at].name for at in order)]
        usual = sorted(rows, key=lambda p: -p.units_out_window)[:8]
        return list(dict.fromkeys([*shown, *(p.name for p in usual)]))

    def others(self, kind: str, line: str, most: int = 30) -> List[str]:
        """Customers, suppliers, categories or places, as many as are worth showing."""
        index = self.kinds[kind]
        if len(index.names) <= most:
            return index.names
        scores: Dict[int, float] = defaultdict(float)
        for piece in _pieces(line):
            for w, sure in index.like(piece).items():
                for at in index.where[w]:
                    scores[at] += sure * index.weight[w]
        return [index.names[at] for at in sorted(scores, key=lambda at: -scores[at])[:most]]

    # ---------------- back to the shop ----------------

    def find(self, said: str) -> Found:
        """The products meant by [said], a name or a part of one."""
        plain = hearing.plain(said)
        if not plain:
            return Found("none")
        by_code = self.facts.lookup(said.strip())
        if by_code is not None:
            return Found("one", [by_code])
        exact = self._exact.get(plain)
        if exact:
            return Found("one" if len(exact) == 1 else "several", exact)
        group = self._groups.get(_one_of_many(plain), [])
        if len(group) > 1:
            return Found("several", sorted(group, key=lambda p: (-p.units_out_window, p.name)))
        wanted = [w for w in plain.split() if w not in _SMALL] or plain.split()
        scores = self.products.scores(wanted)
        joined = "".join(wanted)
        if len(wanted) > 1 and (not scores or max(scores.values()) < 0.85):
            # "Ben a drill" and "bora line" are one word each.
            for at, score in self.products.scores([joined]).items():
                scores[at] = max(scores.get(at, 0.0), score)
        good = {at: s for at, s in scores.items() if s >= 0.8}
        if not good:
            return Found("none")
        top = max(good.values())
        kept = [at for at, s in good.items() if s >= top - 0.06]
        if len(kept) > 1:
            # "Dolo 650" is all there is to one name and half of another.
            cover = {at: _covered(wanted, self.products.words[at]) for at in kept}
            fullest = max(cover.values())
            close = [at for at in kept if cover[at] >= fullest - 0.12]
            kept = close if fullest >= 0.6 else kept
        rows = sorted((self.facts.products[at] for at in kept), key=lambda p: (-p.units_out_window, p.name))
        # "Frooti" sounds like fruit jam, and is none. What is only alike is asked about.
        surely = [p for p in rows if self._said(wanted, p)]
        if not surely:
            return Found("maybe", rows[:4])
        return Found("one" if len(surely) == 1 else "several", surely)

    def _said(self, wanted: Sequence[str], p: ProductFact) -> bool:
        """Whether what was said is written on [p], and does not only sound like it."""
        known = hearing.words(f"{p.name} {p.brand}")
        joined = "".join(wanted)
        near = sum(1 for w in wanted if any(hearing.alike(w, k) >= SURE or k.startswith(w) and (len(w) > 2 or w.isdigit()) for k in known))
        # "Sarf exel" is nearly right twice, and nothing else is.
        both = len(wanted) > 1 and all(any(hearing.alike(w, k) >= ALIKE for k in known) for w in wanted)
        return near * 2 > len(wanted) or both or any(hearing.alike(joined, k) >= SURE for k in known)

    def one(self, kind: str, said: str) -> Tuple[str, List[str]]:
        """(the name, others it could be). The name is empty when there is none or more than one."""
        index = self.kinds[kind]
        plain = hearing.plain(said)
        for name in index.names:
            if hearing.plain(name) == plain:
                return name, []
        if kind == "place":
            # Whoever worked there for years goes on saying "godown".
            for name, now in self.facts.places_before.items():
                if hearing.plain(name) == plain:
                    return now, []
        wanted = [w for w in plain.split() if w not in _POLITE] or plain.split()
        good = sorted(((s, at) for at, s in index.scores(wanted).items() if s >= 0.75), key=lambda row: -row[0])
        if not good:
            return "", []
        close = [index.names[at] for s, at in good if s >= good[0][0] - 0.05]
        return (close[0], []) if len(close) == 1 else ("", close)


    def groups(self, kind: str, said: str) -> Tuple[List[str], List[str]]:
        """(every one that is named, others it could be): "Dairy, Snacks" are two categories."""
        name, choices = self.one(kind, said)
        if name or ", " not in said:
            return [name] if name else [], choices
        found = [self.one(kind, part) for part in said.split(", ")]
        unclear = next((others for name, others in found if not name), None)
        return ([], unclear) if unclear is not None else (list(dict.fromkeys(name for name, _ in found)), [])

    def surely(self, name: str, said: str) -> bool:
        """Whether every word of [said] is one of [name], as good as letter for letter."""
        known = hearing.words(name)
        return all(any(hearing.alike(w, k) >= SURE for k in known) for w in hearing.words(said) if w not in _POLITE)

    def number_in_name(self, name: str, n: float) -> bool:
        """Whether [n] stands in what [name] can mean: the 650 of Dolo 650, the 500 of "500mg"."""
        said = f"{n:g}"
        return any(re.match(rf"{re.escape(said)}(?![\d.])", w) for p in self.find(name).products for w in hearing.words(p.name))


_POLITE = frozenset("ji bhai sahab madam sir wale wala the from in".split())


def _pieces(line: str) -> List[str]:
    """The words of [line], and neighbours as one word: "good day" is "goodday" on some packs."""
    said = hearing.words(line)[:40]
    telling = [w for w in said if w not in _SMALL]
    return list(dict.fromkeys([*telling, *("".join(said[i : i + n]) for n in (2, 3) for i in range(len(said) - n + 1))]))


def _covered(wanted: Sequence[str], name: Sequence[str]) -> float:
    """How much of [name] was said."""
    if not name:
        return 0.0
    return sum(1 for w in name if any(w == s or w.startswith(s) and len(s) > 2 or hearing.alike(w, s) >= ALIKE for s in wanted)) / len(name)


def names_for(facts: InventoryFacts) -> Names:
    """The names of a snapshot, made once and kept with it."""
    known: Optional[Any] = getattr(facts, "_names", None)
    if known is None:
        known = Names(facts)
        facts._names = known  # type: ignore[attr-defined]
    return known
