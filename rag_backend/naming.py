"""Whether some words are enough to mean a product.

"Maggi" is, in a shop with one Maggi. "The" is not, though The Power is on the
shelf; nor is "rich", said of the stock, though Rich Dad Poor Dad is. But "The
Power" said whole is that book, and so is "gone girl".

Everything that looks for a name in a sentence asks here, so that they agree.
"""

from __future__ import annotations

import os
import re
from functools import lru_cache
from typing import Any, Dict, FrozenSet, List, Optional, Sequence, Tuple

# Words that hold a sentence together. Never a name, however many names have them.
GLUE = frozenset(
    """
    a an the of is are was were be been am in on at to for from with by as and or but if so than then that this these those
    it its i me my mine we us our ours you your he him his she her hers they them their who whom whose what which when where
    why how all any some no not nor do does did done have has had can could will would shall should may might must about into
    up down out off over there here
    hai hain ho hoon tha the thi ka ki ke ko se mein me main par pe aur ya kya kaun kis ne bhi toh to jo wo woh yeh ye hi na
    """.split()
)

# Said by people who talk about a shop, and yet things a shop can sell.
_GOODS = frozenset(
    """
    aata atta book books cake cakes card chai cheese coffee cream dairy dal daal gold paneer pani petrol pickle sabun snacks
    soap tea tel ticket watch paper pen shirt socks oil salt sugar rice milk
    """.split()
)


@lru_cache(maxsize=1)
def everyday() -> FrozenSet[str]:
    """Words that, alone, point at no product."""
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "everyday_words.txt")
    with open(path, encoding="utf-8") as handle:
        listed = {w for line in handle if not line.startswith("#") for w in line.split()}
    return frozenset(listed | GLUE) - _GOODS


@lru_cache(maxsize=20000)
def is_everyday(word: str) -> bool:
    """Whether [word] alone points at no product: "go", and so "going"."""
    known = everyday()
    if word in known:
        return True
    if word in _GOODS or len(word) < 5:
        return False
    for ending in ("ing", "ed", "es", "s", "er", "est", "ly"):
        if word.endswith(ending):
            root = word[: -len(ending)]
            if root not in _GOODS | GLUE and (root in known or root + "e" in known or len(root) > 3 and root[-1] == root[-2] and root[:-1] in known - GLUE):
                return True
    return False


_ASIDE = re.compile(r"\s*(?:\([^)]*\)?|\[[^\]]*\]?|:.*$|\s-\s*copy\b.*$|\bcopy \d+\s*$)", re.IGNORECASE)
_SIZE = re.compile(r"\d+(?:\.\d+)?(?:g|gm|gms|kg|mg|mcg|ml|l|ltr|cm|mm|m|w|a|gb|mah|pcs|s)$")
_WORD = re.compile(r"\d+\.\d+|[^\W_]+")


@lru_cache(maxsize=20000)
def core(name: str) -> Tuple[str, ...]:
    """What a product is called, without its bracket, subtitle, "Copy 1" or size.

    "Can't Hurt Me (Paperback) - Copy 1" is "can t hurt me".
    """
    short = _WORD.findall(_ASIDE.sub("", name or "").lower()) or _WORD.findall((name or "").lower())
    while len(short) > 1 and _SIZE.match(short[-1]):
        short.pop()
    return tuple(short)


# Where a sentence has room for a name: "how many ___", "___ kitna hai".
_BEFORE = re.compile(
    r"(?:^|\b(?:how many|how much|(?:price|cost|rate|stock|margin|profit|sales|copies|value) (?:of|on|for)|where(?: is| are| s)?|is there(?: any)?|"
    r"find|show(?: me)?|tell me about|about|(?:should|shall) i (?:order|buy)|order|add|remove|take out|sold|sell|deduct|bech\w*|buy|get|got|do (?:we|i) "
    r"(?:have|sell)(?: any)?|more|\d+(?: (?:copies|pieces|pcs|units|packets?) of)?))\s*$"
)
_AFTER = re.compile(
    r"^\s*(?:$|(?:wal[aei]|kitn\w*|ka|ki|ke|ko|kaha\w*|kidhar|kab|price|rate|stock|copies|add|remove|order|mangwa\w*|nikal\w*|bech\w*|"
    r"do (?:i|we) have|in stock|left|available|cost|sells?|(?:hai|hain) (?:kya|kahan)|\d+)\b)"
)


_AFTER_SURELY = re.compile(
    r"^\s*(?:kitn\w*|(?:ka|ki|ke) (?:kitn\w*|rate|price|stock|daam|bhav)|kaha\w*|kidhar|do (?:i|we) have|(?:is |are )?in stock|hai kya|\d+ (?:add|order))\b"
)


def has_room(tokens: Sequence[str], start: int, end: int) -> bool:
    """Whether a name could stand at [start]..[end] of the sentence."""
    before, after = " ".join(tokens[:start]), " ".join(tokens[end:])
    if not before and not after:
        return True
    return bool(
        (before and _BEFORE.search(before)) or (after and not before and _AFTER.search(after)) or _AFTER_SURELY.search(after)
    )


def says_who(said: Sequence[str], name: str) -> str:
    """How well [said], words of [name] in the order they were spoken, mean it.

    "clear": there is a word in it nobody uses for anything else.
    "whole": only everyday words, and they are all of the name, its start, or enough of it.
    "": nothing here but words anybody might say.
    """
    if any(not is_everyday(w) and not w.isdigit() for w in said):
        return "clear"
    called = core(name)
    spoken = [w for w in said if w not in GLUE]
    named = [w for w in called if w not in GLUE]
    together = _runs(tuple(said), called)
    if together and (set(named) <= set(spoken) and named or tuple(said) == called):
        return "whole"
    if together and len(spoken) >= 2:
        return "whole"
    # "The girl", for The Girl with the Dragon Tattoo: how it starts.
    starts = len(said) >= 2 and tuple(said) == called[: len(said)] and said[-1] not in GLUE
    return "whole" if starts else ""


def meant(tokens: Sequence[str], start: int, end: int, name: str) -> bool:
    """Whether [start]..[end] of a sentence is somebody asking for [name]."""
    said = list(tokens[start:end])
    how = says_who(said, name)
    if how != "whole":
        return how == "clear"
    real = [w for w in said if w not in GLUE]
    if len(real) >= 2 and set(w for w in core(name) if w not in GLUE) <= set(real):
        return True                               # "gone girl" is hardly ever said about anything else
    return has_room(tokens, start, end)


def _runs(part: Tuple[str, ...], whole: Tuple[str, ...]) -> bool:
    """Whether [part] stands in [whole] just as it is."""
    return any(whole[i : i + len(part)] == part for i in range(len(whole) - len(part) + 1))


def shared(names: Sequence[str], said: Sequence[str]) -> str:
    """The longest stretch that all of [names] have and [said] touches.

    Two listings of Elegant Board Game are "elegant board game"; a candle and a
    yo-yo that are both elegant are "elegant".
    """
    cores = [core(n) for n in dict.fromkeys(names)]
    first = min(cores, key=len)
    for size in range(len(first), 0, -1):
        for at in range(len(first) - size + 1):
            run = first[at : at + size]
            if any(w in run for w in said) and any(w not in GLUE for w in run) and all(_runs(run, c) for c in cores):
                return " ".join(run)
    return ""


def pairs(name: Sequence[str]) -> Dict[Tuple[str, str], bool]:
    return {(a, b): True for a, b in zip(name, name[1:])}


def spoken_name(name: str, most: int = 4) -> str:
    """[name] as said across a counter: no size, no bracket, not a mile long."""
    kept: List[str] = []
    count = 0
    before = ""
    for word in _ASIDE.sub("", name).split():
        bare = word.lower().strip(".,:;()[]-")
        numbered = before in _NUMBERED and _NUMBER.match(word)
        # "Dolo 650" is its name. "2-Minute", "70g" and "(Pack of 6)" are not.
        if _NUMBER.match(word) and not numbered and not (bare.isdigit() and len(bare) >= 2):
            before = bare
            continue
        if bare not in GLUE and not numbered:
            count += 1
        if count > most:
            break
        kept.append(word)
        before = bare
    while len(kept) > 1 and count > most and kept[-1].lower() in GLUE:
        kept.pop()                                # "The Girl with the" stops at the girl
    return " ".join(kept).rstrip(" -,:;") or name


_NUMBER = re.compile(r"^[(\[]?\d[\w.\-/]*[)\]]?$|^(?:pack|set) of$", re.IGNORECASE)
# "Vol. 1" and "Note 12" are different things from Vol. 2 and Note 11.
_NUMBERED = frozenset("vol volume part no number book season episode size note iphone galaxy type class level".split())


# ---------------------------------------------------------------------------
# Names out of the way
# ---------------------------------------------------------------------------

_HELD = re.compile(r"\bzq\d+\b")


def hold(question: str, facts: Any) -> str:
    """[question] with a marker in place of each name made of ordinary words.

    "Price of The Best of Me" is not about the best seller, and "The Splendid
    and the Vile" is one thing, not two questions. Whoever reads a sentence for
    its meaning reads this one; [release] puts the names back.
    """
    if facts is None or not question or _HELD.search(question):
        return question
    import hearing                                # it reads sentences with the planner

    heard = hearing.listen(question, facts)
    spots = list(re.finditer(r"[^\W_]+", question))
    if [m.group(0).lower() for m in spots] != heard.tokens:
        return question                           # numbers or Hindi were rewritten; leave it as it was
    busy = everyday() | hearing.planner._NEUTRAL | hearing.planner._DOMAIN | hearing._VERB_WORDS | {"and"}
    out, at = [], 0
    for named in heard.names:
        said = heard.tokens[named.start : named.end]
        several = len(named.products) > 1 and len(said) > 1
        if not several and (len(said) < 2 and said[0] not in busy or not any(w in busy or w.isdigit() for w in said)):
            continue
        first, last = spots[named.start], spots[named.end - 1]
        out += [question[at : first.start()], _marker(facts, question[first.start() : last.end()], named)]
        at = last.end()
    return "".join([*out, question[at:]]) if out else question


def _marker(facts: Any, said: str, named: Any) -> str:
    held = getattr(facts, "_held_names", None)
    if held is None:
        held = facts._held_names = {}
    key = (said.lower(), tuple(p.id for p in named.products))
    for marker, (known, _, _) in held.items():
        if known == key:
            return marker
    marker = f"zq{len(held)}"
    held[marker] = (key, said, list(named.products))
    return marker


def held(marker: str, facts: Any) -> Optional[Tuple[str, List[Any]]]:
    """(what was said, the products it could be) for a marker of [hold]."""
    found = (getattr(facts, "_held_names", None) or {}).get(marker)
    return (found[1], found[2]) if found else None


def release(text: str, facts: Any) -> str:
    names = getattr(facts, "_held_names", None)
    return _HELD.sub(lambda m: names[m.group(0)][1] if m.group(0) in names else m.group(0), text) if names and text else text
