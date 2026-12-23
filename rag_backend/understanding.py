"""What someone means, whatever words they used for it.

The rest of Nova is certain and exact, and pays for it by knowing a fixed set of
phrases: "low stock" is answered to the last packet, and "my shelves are looking
empty" is not understood at all. This stands in front of it and turns the second
into the first.

    what was typed
      -> names and numbers are found and lifted out ("colgate" -> a product)
      -> what is left is compared with ``meanings.txt``, by meaning
      -> close to one: its plain sentence is answered, with the names put back
      -> between two:  the model decides, or the person is asked which
      -> close to none: nothing here changes, and the old path goes on

Four rules keep it from being clever at someone's expense:

* **It only rewrites.** Figures still come from the shop's records through the
  same code as before, and a change still needs a yes on a card.
* **Nothing said is dropped.** A name, a number or an "except" that the plain
  sentence has no room for stops the rewrite. "Low stock except Dairy" must never
  quietly become "low stock".
* **What the old path fully understands is left alone**, unless it is about to
  answer something that was not a question about the shop.
* **Close is not enough.** Who owes me and whom I owe sit side by side in any
  model of language. When two such meanings are near, it asks.
"""

from __future__ import annotations

import base64
import hashlib
import json
import math
import os
import re
import struct
from collections import defaultdict
from dataclasses import dataclass, field, replace
from functools import lru_cache
from typing import Any, Dict, List, NamedTuple, Optional, Sequence, Tuple

import concepts
import embedder
import hearing
import language
import planner
import sales_days
from facts import InventoryFacts, ProductFact
from knowledge_graph import graph_for

_HERE = os.path.dirname(__file__)
MEANINGS = os.path.join(_HERE, "meanings.txt")
VECTORS = os.path.join(_HERE, "meanings.vectors.json")

# How near a sentence has to be, measured on evals/meaning.py PRACTICE.
SURE = float(os.environ.get("MEANING_SURE", "0.885"))
CLEAR_OF_NEXT = float(os.environ.get("MEANING_CLEAR", "0.012"))
WORTH_ASKING = 0.875
# The offline matcher has a scale of its own.
SURE_OFFLINE = 0.5
CLEAR_OFFLINE = 0.15
WORTH_ASKING_OFFLINE = 0.3

# Stand-ins for what was lifted out. Real words, so that the sentence still reads
# like one; the same ones are in the vectors.
_STAND_IN = {"p": "Colgate", "c": "Ramesh", "g": "Snacks", "n": "20"}

# Near each other in meaning and nearly the same in answer: no need to ask which.
_FAMILIES = (
    {"low", "out", "buy", "soon", "group_low"}, {"best", "rich", "group_best"}, {"dead", "slow", "much"},
    {"thin", "loss"}, {"owed", "owed_total"}, {"overview", "grow"}, {"worth", "owed_total"} - {"owed_total"},
    {"one_stock", "one_last", "one_should", "did_it", "one_sales"}, {"one_stop", "one_sales"}, {"expiring", "expired"},
    {"catalogue", "count", "overview"}, {"chat", "not_ours"}, {"what_if", "one_should"},
)
# The old path is stopped only for these, however sure of itself it is.
_STOPS = {"by_day", "not_ours", "payable", "what_if", "how_to", "did_it", "one_should", "one_stop"}


class Meaning(NamedTuple):
    id: str
    kind: str                    # ask | do | reply
    say: str
    examples: Tuple[str, ...]

    @property
    def needs(self) -> frozenset:
        return frozenset(re.findall(r"\{(\w)\}", self.say)) | frozenset(
            slot for slot in "pcg" if all(f"{{{slot}}}" in e for e in self.examples)
        )


@lru_cache(maxsize=1)
def meanings() -> Dict[str, Meaning]:
    found: Dict[str, Tuple[str, str, List[str]]] = {}
    current: List[str] = []
    with open(MEANINGS, encoding="utf-8") as handle:
        for line in (raw.strip() for raw in handle):
            head = re.match(r"\[(\w+)\] (\w+): (.+)", line)
            if head:
                current = []
                found[head[1]] = (head[2], head[3], current)
            elif line and not line.startswith("#"):
                current.append(line)
    return {k: Meaning(k, kind, say, tuple(examples)) for k, (kind, say, examples) in found.items()}


def fill(text: str) -> str:
    """An example with its blanks filled, as it is compared."""
    return re.sub(r"\{(\w)\}", lambda m: _STAND_IN[m[1]], text)


def examples() -> List[Tuple[str, str]]:
    return [(m.id, e) for m in meanings().values() for e in m.examples]


def fingerprint() -> str:
    """Changes when the vectors no longer belong to the examples."""
    text = "\n".join([embedder.MODEL, str(embedder.SIZE), *(fill(e) for _, e in examples())])
    return hashlib.sha256(text.encode()).hexdigest()[:16]


def pack(vector: Sequence[float]) -> str:
    return base64.b64encode(struct.pack(f"{len(vector)}b", *(max(-127, min(127, round(v * 400))) for v in vector))).decode()


@lru_cache(maxsize=1)
def _points() -> List[Tuple[str, List[float]]]:
    """Every example as a point. Empty when they are missing or out of date."""
    try:
        with open(VECTORS, encoding="utf-8") as handle:
            stored = json.load(handle)
    except (OSError, ValueError):
        return []
    if stored.get("of") != fingerprint():
        print("[meaning] meanings.vectors.json is out of date; run tools/build_meanings.py")
        return []
    return [
        (name, embedder.unit(struct.unpack(f"{embedder.SIZE}b", base64.b64decode(packed))))
        for (name, _), packed in zip(examples(), stored["vectors"])
    ]


@lru_cache(maxsize=1)
def _shelf() -> concepts.Shelf:
    return concepts.Shelf([e for _, e in examples()])


# ---------------------------------------------------------------------------
# Lifting the names out
# ---------------------------------------------------------------------------


@dataclass
class Sentence:
    """A message with the shop's names and its numbers taken out."""

    said: str
    bare: str = ""                                   # "{p} kitne din chalega"
    products: List[ProductFact] = field(default_factory=list)
    family: str = ""                                 # "Amul", when it could be several products
    customers: List[str] = field(default_factory=list)
    groups: List[Tuple[str, str]] = field(default_factory=list)      # (kind, name)
    numbers: List[str] = field(default_factory=list)
    without: List[Tuple[str, str]] = field(default_factory=list)     # "except Dairy"
    # A comparison ("above 100") that no plain sentence here has room for.
    compared: bool = False
    window: str = ""                                 # "10 days"
    # Only part of a longer name, and an everyday word: "india" of India Gate.
    shaky: bool = False
    # That word is one people use for other things all day: "good", "india".
    everyday: bool = False

    @property
    def slots(self) -> frozenset:
        return frozenset(
            k for k, v in (
                ("p", self.products or self.family), ("c", self.customers), ("g", self.groups), ("n", self.numbers),
            ) if v
        )

    @property
    def product(self) -> str:
        return self.products[0].name if self.products else self.family


_COMPARES = re.compile(
    r"\b(?:above|over|below|under|more than|less than|between|at least|at most|greater|vs|versus|compare\w*|"
    r"se zy?ada|se jyada|se kam|se upar|se neeche)\s+(?:rs |rupees )?\{n\}|\{n\}\s+(?:rupees |rs )?(?:se (?:kam|zy?ada|jyada|upar|neeche)|or more)"
    r"|\{[pg]\}\s+(?:vs|versus|ya|or|and|aur)\s+\{[pg]\}"
)
_EXCEPT_BEFORE = re.compile(
    r"\b(?:except(?: for)?|excluding|without|but not|not|leaving(?: out)?|apart from|other than|besides|minus)(?: in| the| any)*\s*$"
)
_EXCEPT_AFTER = re.compile(r"^\s*(?:ko |ke )?(?:chhod ?kar|chod ?kar|chhod ke|chod ke|ke alawa|ke siva\w*|nahi chahiye)\b")
_WINDOW = re.compile(r"\{n\}\s+(days?|din|weeks?|hafte|months?|mahin\w*)\b")


def lift(said: str, heard: "hearing.Heard", facts: InventoryFacts) -> Sentence:
    """Finds what [said] names, and what is left once it is taken out."""
    sentence = Sentence(said=said)
    tokens = list(heard.tokens) or hearing.words(hearing.latin(said))
    marks: Dict[int, Tuple[int, str, Any]] = {}
    for name in heard.names:
        marks[name.start] = (name.end, "p", name)
        full = len(hearing.words(name.products[0].name)) if name.products else 1
        if name.end - name.start == 1 and full >= 3 and not tokens[name.start].isdigit():
            word = hearing.words(name.products[0].name)[0]
            # The first word of a name is what people call it by. A later one, or
            # a country, is as likely to be just a word.
            sentence.everyday = tokens[name.start] in _JUST_WORDS
            sentence.shaky = sentence.everyday or hearing.sound(tokens[name.start]) != hearing.sound(word)
    taken = {i for start, (end, _, _) in marks.items() for i in range(start, end)}
    for mention in graph_for(facts).link(tokens, ("customer",), taken):
        kind = {"customer": "c", "category": "g", "supplier": "g", "location": "g"}.get(mention.kind)
        if mention.kind == "location" and mention.end - mention.start == 1 and tokens[mention.start] in _THE_SHOP:
            continue                             # "dukaan mein" is all of it, even beside a godown
        if kind and not (mention.end - mention.start == 1 and tokens[mention.start] in planner._DOMAIN):
            marks[mention.start] = (mention.end, kind, mention)
    out: List[str] = []
    at = 0
    while at < len(tokens):
        if at in marks:
            end, slot, thing = marks[at]
            if slot == "p":
                if thing.product is not None:
                    if thing.product not in sentence.products:
                        sentence.products.append(thing.product)
                else:
                    sentence.family = thing.word or " ".join(tokens[at:end])
            elif slot == "c":
                sentence.customers.append(thing.name)
            else:
                before, after = " ".join(out), " ".join(tokens[end:])
                left_out = _EXCEPT_BEFORE.search(before) or _EXCEPT_AFTER.match(after)
                (sentence.without if left_out else sentence.groups).append((thing.kind, thing.name))
                if left_out:
                    out = _EXCEPT_BEFORE.sub("", before).split()
                    skipped = _EXCEPT_AFTER.match(after)
                    at = end + (len(skipped.group(0).split()) if skipped else 0)
                    continue
            out.append(f"{{{slot}}}")
            at = end
        elif re.fullmatch(r"\d+(?:\.\d+)?", tokens[at]) and (tokens[at] != "0" or re.search(r"\d", said)):
            sentence.numbers.append(tokens[at])
            out.append("{n}")
            at += 1
        else:
            out.append("zero" if tokens[at] == "0" else tokens[at])
            at += 1
    sentence.bare = " ".join(out)
    window = _WINDOW.search(sentence.bare)
    if window:
        sentence.window = f"{sentence.numbers[0]} {window[1]}"
    sentence.compared = bool(_COMPARES.search(sentence.bare)) or len(sentence.products) > 1 or len(sentence.numbers) > 2
    return sentence


_THE_SHOP = frozenset("dukaan dukan shop store dukaanein".split())
_JUST_WORDS = frozenset("india gate mother good day red label cycle clinic plus tide wheel sun top super gold fresh new real pure star king".split())


# ---------------------------------------------------------------------------
# Comparing meanings
# ---------------------------------------------------------------------------


class Match(NamedTuple):
    meaning: Meaning
    score: float


def asked_as(sentence: Sentence) -> str:
    """[sentence] the way it is compared."""
    # As it was written when nothing had to be taken out: the model reads Hindi
    # script better than its spelling in English letters.
    return fill(sentence.bare) if sentence.slots or sentence.without else sentence.said


def variants(
    sentence: Sentence, heard: "hearing.Heard", facts: InventoryFacts, about: Optional[ProductFact] = None
) -> List[Sentence]:
    """[sentence], and other ways to take it apart when a part is doubtful.

    "घट गया" sounds like the Gate of India Gate rice, and "the rate of one
    Dettol" has no number in it. Both readings are tried and the nearer wins.
    """
    found = [sentence]
    if about is not None and not sentence.slots and len(sentence.bare.split()) <= 5:
        # "Rate kya hai", said right after asking about Maggi, is Maggi's.
        found.append(replace(sentence, products=[about], bare="{p} " + sentence.bare))
    if sentence.numbers == ["1"] and re.search(r"\b(?:one|ek|a)\b", hearing.latin(sentence.said).lower()):
        single = replace(sentence, numbers=[], bare=" ".join(w for w in sentence.bare.split() if w != "{n}"))
        found.append(single)
    if sentence.shaky:
        without = hearing.Heard(sentence.said, sentence.said, hearing.plain(sentence.said).split(), [], 0.0)
        plain = lift(sentence.said, without, facts)
        # "Kis cheez ka stock ghat gaya" asks which one, so it cannot name one.
        found = [plain] if _WHICH.search(plain.bare) else [*found, plain]
    return found


_UNITS = frozenset(
    "packet packets pack piece pieces pcs units unit bottle bottles box boxes kg kilo litre dozen darjan nag strip strips ji".split()
)
_WHICH = re.compile(r"\b(?:which|what|kis|kaun\w*|kon\w*|kiska|kiski)\b")

# Google knows more ways of saying a thing; the ideas in ``concepts.py`` are not
# led astray by "my shop" or "a list of". Together they beat either alone.
IDEAS_COUNT = 0.10


def rank(sentence: Sentence) -> Tuple[List[Match], bool]:
    """Every meaning, nearest first, and whether Google helped to say so."""
    names = [name for name, _ in examples()]
    points = _points()
    vector = None
    if points and embedder.available():
        vector = embedder.vector(asked_as(sentence))
    scores = _shelf().scores(sentence.bare)
    if vector is not None:
        scores = [math.sumprod(vector, point) + IDEAS_COUNT * shared for (_, point), shared in zip(points, scores)]
    best: Dict[str, List[float]] = defaultdict(list)
    for name, score in zip(names, scores):
        best[name].append(score)
    known = meanings()
    found = []
    for name, values in best.items():
        values.sort(reverse=True)
        # One lucky example is not a meaning; two are.
        found.append(Match(known[name], 0.7 * values[0] + 0.3 * values[min(1, len(values) - 1)]))
    found.sort(key=lambda m: -m.score)
    return found, vector is not None


# ---------------------------------------------------------------------------
# Deciding
# ---------------------------------------------------------------------------


@dataclass
class Reading:
    """What a message was taken to mean."""

    meaning: str
    kind: str                                # ask | do | reply | choose
    say: str = ""                            # the plain sentence, names put back
    score: float = 0.0
    by: str = ""                             # meaning | words | model
    options: List[Tuple[str, str]] = field(default_factory=list)      # (label, sentence)
    sentence: Optional[Sentence] = None


def _fits(meaning: Meaning, sentence: Sentence) -> bool:
    return meaning.needs <= sentence.slots


def _related(a: str, b: str) -> bool:
    return any(a in family and b in family for family in _FAMILIES)


# With a category named, the whole-shop question is about that category.
_IN_GROUP = {"low": "group_low", "out": "group_low", "catalogue": "group_list", "worth": "group_worth", "best": "group_best"}


def compose(meaning: Meaning, sentence: Sentence) -> Optional[str]:
    """The plain sentence with everything that was named put back, or None when
    it has no room for something that was said."""
    if sentence.compared:
        return None
    say = meaning.say
    left = set(sentence.slots) - meaning.needs - {"p" if meaning.kind == "reply" else ""}
    if "g" in left and meaning.id in _IN_GROUP and not sentence.without:
        meaning = meanings()[_IN_GROUP[meaning.id]]
        say = meaning.say
        left.discard("g")
    if "g" in left and meaning.kind == "ask":
        say += " in {g}"
        left.discard("g")
    if "n" in left and (sentence.window or meaning.id in {"did_it", "one_should"}):
        if sentence.window and meaning.id in {"expiring", "dead", "soon", "one_sales"}:
            say += f" in {sentence.window}"
        left.discard("n")
    if meaning.id == "spent":
        say = f"spent {{n}} {_what_for(sentence)}"
    if left & {"p", "c"} or "n" in left:
        return None
    if len(sentence.numbers) > 1 and meaning.kind == "do":
        return None
    say = (
        say.replace("{p}", sentence.product)
        .replace("{c}", sentence.customers[0] if sentence.customers else "")
        .replace("{g}", " and ".join(name for _, name in sentence.groups))
        .replace("{n}", sentence.numbers[0] if sentence.numbers else "")
    )
    if sentence.without:
        say += " except " + " and ".join(name for _, name in sentence.without)
    return " ".join(say.split())


_NOT_A_REASON = frozenset(
    "rupaye rupees rupee rs spent spend paid pay gave give diya diye di gaye gaya lag lage kharch kharcha hua hue expense i we "
    "to the a an on for in of ko ka ke ki mein me ne ho add note likho likh aaj today my some and went se wale wala".split()
)


def _what_for(sentence: Sentence) -> str:
    kept = [w for w in sentence.bare.replace("{n}", " ").split() if w not in _NOT_A_REASON]
    return "on " + " ".join(kept[:4]) if kept else ""


# How a choice is shown, in English and in Hindi. The rest go by their sentence.
_SHOWN = {
    "low": ("What is low", "Kya kam hai"),
    "out": ("What is out of stock", "Kya khatam hai"),
    "buy": ("What should I order", "Kya mangwana hai"),
    "best": ("What sells most", "Sabse zyada kya bikta hai"),
    "dead": ("What is not selling", "Kya nahi bik raha"),
    "slow": ("What sells least", "Sabse kam kya bikta hai"),
    "worth": ("What my stock is worth", "Mera maal kitne ka hai"),
    "owed": ("Who owes me money", "Kisse paise lene hain"),
    "owed_total": ("Total money people owe me", "Kul kitna paisa lena hai"),
    "soon": ("What will finish first", "Pehle kya khatam hoga"),
    "much": ("What I have too much of", "Kya zyada pada hai"),
    "thin": ("Where I earn the least", "Kis mein kam kamai hai"),
    "rich": ("Where I earn the most", "Kis mein zyada kamai hai"),
    "loss": ("What I sell at a loss", "Kis mein nuksaan hai"),
    "grow": ("How to grow my business", "Dhanda kaise badhaun"),
    "costly": ("Most costly product", "Sabse mehenga product"),
    "cheap": ("Cheapest product", "Sabse sasta product"),
    "count": ("How many products I have", "Kitne products hain"),
    "expiring": ("What will expire soon", "Kya jaldi expire hoga"),
    "expired": ("What has expired", "Kya expire ho gaya"),
    "overview": ("How my shop is doing", "Dukaan ka haal"),
    "catalogue": ("Show all products", "Saare products dikhao"),
    "log": ("My orders", "Mere orders"),
    "setup": ("How my stock is set up", "Stock kaise rakha hai"),
    "by_category": ("Which category has the most", "Kis category mein zyada maal hai"),
    "average": ("Average price", "Average rate"),
    "one_stock": ("How many {p}", "{p} kitna hai"),
    "one_price": ("Price of {p}", "{p} ka rate"),
    "one_cost": ("What {p} costs me", "{p} kitne mein padta hai"),
    "one_profit": ("Profit on {p}", "{p} pe kitni kamai"),
    "one_last": ("How long {p} will last", "{p} kitne din chalega"),
    "one_place": ("Where {p} is kept", "{p} kahan rakha hai"),
    "one_supplier": ("Who supplies {p}", "{p} kaun deta hai"),
    "one_sales": ("How many {p} sold", "{p} kitna bika"),
    "one_should": ("Should I order {p}", "{p} mangwana chahiye kya"),
    "one_stop": ("Is {p} worth keeping", "{p} rakhna chahiye kya"),
    "did_it": ("How many {p}", "{p} kitna hai"),
    "group_low": ("What is low in {g}", "{g} mein kya kam hai"),
    "group_list": ("Show {g}", "{g} dikhao"),
    "group_worth": ("What {g} is worth", "{g} ka maal kitne ka hai"),
    "group_best": ("What sells most in {g}", "{g} mein kya zyada bikta hai"),
    "person_owes": ("How much {c} owes me", "{c} se kitna lena hai"),
    "add": ("Add {n} {p}", "{n} {p} add karo"),
    "take": ("Take out {n} {p}", "{n} {p} nikalo"),
    "damaged": ("{n} {p} damaged", "{n} {p} kharab ho gaye"),
    "order": ("Order {n} {p}", "{n} {p} mangwao"),
    "paid": ("{c} paid {n}", "{c} ne {n} diye"),
    "nudge": ("Remind {c} to pay", "{c} ko yaad dilao"),
    "reprice": ("Change price of {p} to {n}", "{p} ka rate {n} karo"),
}


def _label(meaning: Meaning, sentence: Sentence) -> Optional[Tuple[str, str]]:
    """What to show for [meaning], and the sentence it stands for."""
    say = compose(meaning, sentence) if _fits(meaning, sentence) else None
    if say is None or meaning.kind == "reply":
        return None
    name = _IN_GROUP.get(meaning.id, meaning.id) if sentence.groups else meaning.id
    shown = _SHOWN.get(name, (say, say))[language.is_hinglish(sentence.said)]
    if sentence.without or sentence.window or ("{g}" not in shown and sentence.groups):
        shown = say                              # something was said that the short form has no place for
    shown = (
        shown.replace("{p}", sentence.product)
        .replace("{c}", sentence.customers[0] if sentence.customers else "")
        .replace("{g}", " and ".join(name for _, name in sentence.groups))
        .replace("{n}", sentence.numbers[0] if sentence.numbers else "")
    )
    return shown[:1].upper() + re.sub(r"\bi\b", "I", shown[1:]), say


def read(
    said: str,
    heard: "hearing.Heard",
    facts: InventoryFacts,
    handled: bool = False,
    already: Optional[str] = None,
    about: Optional[ProductFact] = None,
) -> Optional[Reading]:
    """What [said] means, or None to leave it to the rest of Nova.

    [handled] is whether the rest already understands every word of it, and
    [already] the meaning it would take from them, when that is one of these.
    [about] is the product being talked about.
    """
    first = lift(said, heard, facts)
    if all(w.startswith("{") or w in _UNITS for w in first.bare.split()):
        return None                              # only a name or a number: an answer to something
    ruled = by_rule(first)
    if ruled and handled and meanings()[ruled].kind == "ask":
        # The rest has read every word, "the most" of "who owes me the most"
        # too. Only a different idea is worth putting in its place.
        ruled = None if already is None or _related(already, ruled) or already == ruled else ruled
    if ruled and meanings()[ruled].needs <= first.slots:
        return _settle(Match(meanings()[ruled], 1.0), first, "rule")
    ranked = [(s, *rank(s)) for s in variants(first, heard, facts, about)]
    ranked = [r for r in ranked if r[1]]
    if not ranked:
        return None
    # A doubtful name or number has to earn its place, and so has a product
    # nobody mentioned.
    def worth(r: Tuple[Sentence, List[Match], bool]) -> float:
        doubtful = r[0] is first and (first.shaky or first.numbers == ["1"])
        unsaid = bool(r[0].products) and not first.products
        return r[1][0].score - (0.015 if doubtful else 0.02 if unsaid else 0.0)

    sentence, found, by_meaning = max(ranked, key=worth)
    sure, clear, asking = (
        (SURE, CLEAR_OF_NEXT, WORTH_ASKING) if by_meaning else (SURE_OFFLINE, CLEAR_OFFLINE, WORTH_ASKING_OFFLINE)
    )
    top, by = found[0], "meaning" if by_meaning else "words"
    if handled:
        return _overrule(found, sentence, already, sure, clear, by)
    # A meaning that needs a product is no use without one. If that is what the
    # sentence is about, the name is the part nobody here knows, and a missing
    # number is asked for by whoever does the adding and the ordering.
    if not _fits(top.meaning, sentence):
        if top.score >= sure:
            return None
        found = [m for m in found if _fits(m.meaning, sentence)]
        if not found:
            return None
        top = found[0]
    rival = next((m for m in found[1:] if not _related(m.meaning.id, top.meaning.id) and _fits(m.meaning, sentence)), None)
    margin = top.score - (rival.score if rival else 0.0)
    if top.score >= sure and margin >= clear:
        return _settle(top, sentence, by)
    if top.meaning.id == "chat":
        return None
    if top.meaning.id == "not_ours":
        # Little like anything here, and nearest to what is not ours.
        return _settle(top, sentence, by) if by_meaning else None
    if top.score < asking:
        return None
    options = list(dict(o for o in (_label(m.meaning, sentence) for m in found[:6]) if o).items())[:3]
    if len(options) < 2:
        return _settle(top, sentence, by) if options and top.score >= sure else None
    return Reading("choose", "choose", score=top.score, by=by, options=options, sentence=sentence)


# Told apart by who does the paying and by an "if", which are small words with
# everything resting on them. Said plainly enough, these need no comparing.
_RULES = (
    ("owed", re.compile(
        r"\b(?:who|whom|people|customers?|anyone|anybody|kaun|kisko|kisse|kis kis|kin)\b.*"
        r"(?:\b(?:give|gives|pay|pays|owe|owes|return) (?:me|us)\b"
        r"|\b(?:call|ring|remind|chase|ask|phone|message)\b.* for (?:the |my )?(?:payments?|money|dues?)\b)"
    )),
    ("payable", re.compile(
        r"\b(?:do|should|must|have|need) (?:i|we)\b(?: \w+){0,4} (?:pay|owe)\b(?! me| us)|\b(?:i|we) (?:owe|have to pay|need to pay|must pay)\b"
        r"|\b(?:mujhe|humein|hume|maine|mere ko)\b(?: \w+){0,4} (?:dena|dene|chukana|chukane)\b"
        r"|\b(?:kisko|kis ko|kise)\b(?: \w+){0,3} (?:dena|dene|chukana|chukane)\b"
        r"|\bsupplier\w*\b(?: \w+){0,4} (?:dena|dene|to pay|unpaid)\b"
    )),
    # Money stuck in goods is dead stock. Stuck with people, it is owed.
    ("dead", re.compile(
        r"\b(?:paisa|paise|money|cash)\b.*\b(?:maal|saman|stock|cheez|item|items|product|products|goods)\b.*\b(?:atk\w*|phas\w*|fas\w*|ruk\w*|stuck|blocked|locked)\b"
    )),
    # "Sell Maggi at 15" sets a price; "sell 15 Maggi" takes stock out.
    ("reprice", re.compile(r"(?:^|\b(?:now|please|to|se) )sell(?:ing)? \{p\} (?:at|for) (?:rs |rupees )?\{n\}(?: rupees| rs| each)?$")),
    ("what_if", re.compile(
        r"\b(?:what|kya) (?:if|happens if|ho\w* agar)\b.*\{p\}.*\{n\}|\b(?:if|agar) (?:i |we |main |hum )?.*\{p\}.*\{n\}|\b(?:if|agar)\b.*\{n\}.*\{p\}"
        r"|\{p\}.*\{n\}.*\b(?:to kya|to bikega|sahi rahega|theek rahega|chalega kya)\b"
    )),
    ("one_stop", re.compile(r"\b(?:stop|quit) (?:selling|keeping|buying|ordering)\b.*\{p\}|\{p\}.*\bband (?:kar|karun|karu|kardun)\b")),
    ("one_should", re.compile(r"\b(?:should|shall) (?:i|we) (?:order|buy|get|reorder|restock)\b.*\{p\}")),
    ("did_it", re.compile(r"^(?:did|have|has|were|was)\b.*\{n\}.*\{p\}|^kya \{n\} \{p\}|\{n\} \{p\}.* kya$")),
)


def by_rule(sentence: Sentence) -> Optional[str]:
    if sales_days.asks(sentence.bare) and not sentence.customers:
        return "by_day"
    for name, pattern in _RULES:
        if pattern.search(sentence.bare) and (name != "what_if" or sentence.products) and (name != "owed" or not sentence.slots):
            return name
    return None


# How much nearer another meaning must be than the one the old path has in mind.
OVERRULED_BY = 0.06
CERTAIN = 0.98
CERTAIN_BY = 0.05


def _overrule(
    found: List[Match], sentence: Sentence, already: Optional[str], sure: float, clear: float, by: str
) -> Optional[Reading]:
    """Steps in where the old path has every word and the wrong idea.

    "What can I do to sell more" has "sell" and "more" in it, which is all a best
    seller needs. And some questions were never about the shop's records.
    """
    top = found[0]
    if top.score < sure or not _fits(top.meaning, sentence) or top.meaning.id == already:
        return None
    if top.meaning.id in _STOPS:
        rest = next((m for m in found[1:] if m.meaning.id not in _STOPS), None)
        return _settle(top, sentence, by) if top.score - (rest.score if rest else 0.0) >= 2 * clear else None
    if by != "meaning":
        return None
    if already is None:
        # Understood as something with no name here. Only as good as certain,
        # with all that was said accounted for, is reason enough to differ.
        rest = next((m for m in found[1:] if not _related(m.meaning.id, top.meaning.id)), None)
        certain = top.score >= CERTAIN and top.score - (rest.score if rest else 0.0) >= CERTAIN_BY
        return _settle(top, sentence, by) if certain and top.meaning.needs == sentence.slots else None
    if _related(top.meaning.id, already):
        return None
    theirs = next((m.score for m in found if m.meaning.id == already), 0.0)
    return _settle(top, sentence, by) if top.score - theirs >= OVERRULED_BY else None


def guesses(sentence: Sentence) -> List[Tuple[str, str, str]]:
    """The three nearest meanings as (label, sentence, id), however far off."""
    found, _ = rank(sentence)
    near: List[Tuple[str, str, str]] = []
    for match in found:
        option = _label(match.meaning, sentence) if match.score > 0 else None
        if option and option[1] not in {n[1] for n in near}:
            near.append((*option, match.meaning.id))
    return near[:3] if len(near) >= 2 else []


def _settle(match: Match, sentence: Sentence, by: str) -> Optional[Reading]:
    meaning = match.meaning
    if meaning.id == "chat":
        return None                              # conversation.py has the manners
    if meaning.kind == "reply":
        return Reading(meaning.id, "reply", score=match.score, by=by, sentence=sentence)
    say = compose(meaning, sentence)
    return Reading(meaning.id, meaning.kind, say, match.score, by, sentence=sentence) if say else None
