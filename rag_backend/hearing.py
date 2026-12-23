"""What was meant, from what the recogniser wrote down.

Everything after this module matches spelling. Speech does not arrive spelled:
"Maggi" comes in as *maigi*, "Parle-G" as *parlay ji*, "Surf Excel" as *self
excel*, twenty as *bees*, milk as *doodh*, and all of it in Hindi script when
the Hindi recogniser is on. None of that is the speaker's mistake, so none of
it is theirs to repeat.

``listen`` turns the sentence into the words the rest of Nova knows, using two
things the recogniser did not have: how words sound in an Indian accent, and
what this particular shop sells. It never invents. A name that sounds like
nothing on the shelves is left exactly as it was said, and anything that would
change stock is still shown on a card before it happens.
"""

from __future__ import annotations

import os
import re
from collections import defaultdict
from dataclasses import dataclass, field
from functools import lru_cache
from typing import Any, Dict, Iterable, List, Optional, Sequence, Set, Tuple

from rapidfuzz import process
from rapidfuzz.distance import Indel

import actions
import conversation
import naming
import pending
import planner
from facts import InventoryFacts, ProductFact
from knowledge_graph import _BUSINESS_SUFFIX, COMMON_WORDS, KnowledgeGraph, graph_for, words

# ---------------------------------------------------------------------------
# Hindi script
# ---------------------------------------------------------------------------

_CONSONANTS = {
    "क": "k", "ख": "kh", "ग": "g", "घ": "gh", "ङ": "n", "च": "ch", "छ": "chh", "ज": "j", "झ": "jh", "ञ": "n",
    "ट": "t", "ठ": "th", "ड": "d", "ढ": "dh", "ण": "n", "त": "t", "थ": "th", "द": "d", "ध": "dh", "न": "n",
    "प": "p", "फ": "f", "ब": "b", "भ": "bh", "म": "m", "य": "y", "र": "r", "ल": "l", "व": "w", "श": "sh",
    "ष": "sh", "स": "s", "ह": "h", "ळ": "l",
}
_VOWELS = {
    "अ": "a", "आ": "a", "इ": "i", "ई": "i", "उ": "u", "ऊ": "u", "ए": "e", "ऐ": "ai", "ओ": "o", "औ": "au",
    "ऑ": "o", "ऍ": "e", "ऋ": "ri",
}
_MATRAS = {
    "ा": "a", "ि": "i", "ी": "i", "ु": "u", "ू": "u", "े": "e", "ै": "ai", "ो": "o", "ौ": "au", "ॉ": "o",
    "ॅ": "e", "ृ": "ri",
}
_NUKTA = {"ज़": "z", "फ़": "f", "ड़": "d", "ढ़": "dh", "क़": "k", "ख़": "kh", "ग़": "g"}
_DEVANAGARI = re.compile(r"[\u0900-\u097F]")
_DIGITS = str.maketrans("०१२३४५६७८९", "0123456789")


def is_devanagari(text: str) -> bool:
    return bool(_DEVANAGARI.search(text or ""))


def _romanise(word: str) -> str:
    """One Hindi word in Latin letters, silent vowels dropped: कितना -> kitna."""
    for pair, plain in _NUKTA.items():
        word = word.replace(pair, f"\0{plain}\0")
    # (letters, is it a vowel, is it one Hindi leaves unwritten)
    parts: List[Tuple[str, bool, bool]] = []
    chars = re.findall(r"\0[a-z]+\0|.", word)
    for i, ch in enumerate(chars):
        after = chars[i + 1] if i + 1 < len(chars) else ""
        plain = ch.strip("\0") if ch.startswith("\0") else _CONSONANTS.get(ch)
        if plain:
            parts.append((plain, False, False))
            if after not in _MATRAS and after != "्":
                parts.append(("a", True, True))
        elif ch in _MATRAS:
            parts.append((_MATRAS[ch], True, False))
        elif ch in _VOWELS:
            parts.append((_VOWELS[ch], True, False))
        elif ch in "ंँ":
            # Colours the vowel before it, so for silence it counts as one.
            parts.append(("n", True, False))
        elif ch not in "़्ः":
            parts.append((ch, False, False))
    if parts and parts[-1][2]:
        parts.pop()
    kept = []
    for i, (letters, vowel, unwritten) in enumerate(parts):
        # An unwritten vowel between two spoken syllables is silent.
        silent = (
            unwritten and i >= 2 and i + 2 < len(parts)
            and kept and parts[i - 2][1] and not parts[i + 1][1] and parts[i + 2][1]
        )
        if not silent:
            kept.append(letters)
    return "".join(kept)


def _script(word: str) -> str:
    """A Hindi spelling with the differences recognisers are casual about removed."""
    for given, kept in (("़", ""), ("ँ", "ं"), ("ी", "ि"), ("ू", "ु"), ("ई", "इ"), ("ऊ", "उ"), ("ऑ", "ओ"), ("ॉ", "ो"), ("ऐ", "ए"), ("ै", "े"), ("ॅ", "े"), ("ऍ", "ए")):
        word = word.replace(given, kept)
    return word


# English, as a Hindi recogniser writes it down. Read letter by letter "ट्वेंटी"
# is "twenti" and "इज" is "ij", so these few words are looked up instead. Left
# out where Hindi has a word of its own in the same spelling ("लो", "इन").
_WRITTEN_IN_HINDI: Dict[str, str] = {
    _script(written): english
    for english, spellings in {
        "add": "ऐड एड ऐड्ड", "remove": "रिमूव", "reduce": "रिड्यूस", "increase": "इनक्रीज इंक्रीज", "minus": "माइनस",
        "put": "पुट", "sold": "सोल्ड", "received": "रिसीव्ड", "receive": "रिसीव", "order": "ऑर्डर", "reorder": "रीऑर्डर",
        "how": "हाउ हाऊ", "much": "मच", "many": "मेनी मैनी", "what": "व्हाट वॉट वाट", "which": "विच व्हिच", "who": "हू",
        "is": "इज", "the": "द", "of": "ऑफ", "my": "माय", "show": "शो", "from": "फ्रॉम", "and": "एंड", "left": "लेफ्ट",
        "running": "रनिंग", "out": "आउट", "stock": "स्टॉक", "price": "प्राइस", "today": "टुडे", "yesterday": "यस्टरडे",
        "sales": "सेल्स", "profit": "प्रॉफिट", "total": "टोटल", "money": "मनी", "owes": "ओज", "top": "टॉप",
        "best": "बेस्ट", "selling": "सेलिंग", "seller": "सेलर", "expiring": "एक्सपायरिंग", "expired": "एक्सपायर्ड",
        "expiry": "एक्सपायरी", "payment": "पेमेंट", "remind": "रिमाइंड", "reminder": "रिमाइंडर", "send": "सेंड",
        "customer": "कस्टमर", "supplier": "सप्लायर", "pieces": "पीसेस", "packet": "पैकेट", "packets": "पैकेट्स",
        "yes": "यस येस", "no": "नो", "okay": "ओके", "cancel": "कैंसिल कैंसल", "confirm": "कन्फर्म कंफर्म", "please": "प्लीज",
        "one": "वन", "two": "टू", "three": "थ्री", "four": "फोर", "five": "फाइव", "six": "सिक्स", "seven": "सेवन",
        "eight": "एट", "nine": "नाइन", "ten": "टेन", "eleven": "इलेवन", "twelve": "ट्वेल्व", "thirteen": "थर्टीन",
        "fourteen": "फोर्टीन", "fifteen": "फिफ्टीन", "sixteen": "सिक्सटीन", "seventeen": "सेवेंटीन", "eighteen": "एटीन",
        "nineteen": "नाइनटीन नाइंटीन", "twenty": "ट्वेंटी ट्वेन्टी", "thirty": "थर्टी", "forty": "फोर्टी फॉर्टी",
        "fifty": "फिफ्टी", "sixty": "सिक्सटी", "seventy": "सेवेंटी", "eighty": "एटी", "ninety": "नाइंटी",
        "hundred": "हंड्रेड", "thousand": "थाउजेंड थाउजंड", "dozen": "डजन", "half": "हाफ",
    }.items()
    for written in spellings.split()
}


def latin(text: str) -> str:
    """[text] with any Hindi script written in Latin letters."""
    if not is_devanagari(text):
        return text or ""
    text = text.translate(_DIGITS).replace("।", ". ")
    return re.sub(
        r"[\u0900-\u097F]+", lambda m: _WRITTEN_IN_HINDI.get(_script(m.group(0))) or _romanise(m.group(0)), text
    )


# ---------------------------------------------------------------------------
# How a word sounds
# ---------------------------------------------------------------------------

# A letter said by its name: the G of Parle-G arrives as "ji".
_LETTER_NAMES = {
    "b": "bi", "c": "si", "d": "di", "e": "i", "f": "ef", "g": "ji", "h": "ech", "j": "je", "k": "ke", "l": "el",
    "m": "em", "n": "en", "o": "o", "p": "pi", "q": "kyu", "r": "ar", "s": "es", "t": "ti", "u": "yu", "v": "vi",
    "w": "dablyu", "x": "eks", "y": "vai", "z": "jed",
}
_FOLDS: Tuple[Tuple[str, str], ...] = tuple(
    (pattern, plain)
    for pattern, plain in (
        (r"tch", "ch"), (r"ck", "k"), (r"dge", "j"), (r"ph", "f"), (r"sch", "sk"), (r"tion", "shan"),
        (r"x", "ks"), (r"qu?", "k"), (r"w", "v"), (r"z", "j"),
        (r"c(?=[eiy])", "s"), (r"c(?!h)", "k"),
        # Breath and place that Indian languages split and recognisers merge.
        (r"chh", "ch"), (r"(?<=[bdgjkpt])h", ""), (r"sh", "s"), (r"(?<=[aeiou])h(?![aeiou])", ""),
        (r"(?:ee|ea|ie|ey|y$|y(?![aeiou]))", "i"), (r"(?:oo|ou|ue|ew)", "u"), (r"(?:ai|ay|ei)", "e"),
        (r"(?:au|aw|oa|ow)", "o"), (r"aa+", "a"),
        (r"(.)\1+", r"\1"),
        # A final e is silent in English ("rate") and light in Hindi ("kure").
        (r"(?<=[^aeiou])e$", ""),
    )
)
_COMPILED = [(re.compile(p), r) for p, r in _FOLDS]
_VOWEL = re.compile(r"[aeiou]+")


@lru_cache(maxsize=20000)
def sound(word: str) -> str:
    """A word as it is heard, so spellings of one sound come out the same."""
    w = word.lower()
    if len(w) == 1 and w.isalpha():
        w = _LETTER_NAMES.get(w, w)
    for pattern, plain in _COMPILED:
        w = pattern.sub(plain, w)
    return w


@lru_cache(maxsize=20000)
def _bones(heard: str) -> str:
    """The consonants, which survive an accent far better than the vowels."""
    lead = heard[:1] if heard[:1] in "aeiou" else ""
    return ("a" if lead else "") + _VOWEL.sub("", heard)


@lru_cache(maxsize=50000)
def alike(a: str, b: str) -> float:
    """How alike two words sound, from 0 to 1."""
    if a == b:
        return 1.0
    x, y = sound(a), sound(b)
    if x == y:
        return 0.99
    p, q = _bones(x), _bones(y)
    whole = Indel.normalized_similarity(x, y)
    bones = Indel.normalized_similarity(p, q)
    score = 0.5 * whole + 0.5 * bones
    if p == q and len(p) > 1:
        score = max(score, 0.86)
    if x[:1] != y[:1] and not (x[:1] in "aeiou" and y[:1] in "aeiou"):
        # People and recognisers alike get the start of a word right.
        score -= 0.12
    return max(0.0, score)


def _closest(said: str, choices: List[str], sounds: List[str], limit: int = 12) -> List[str]:
    """The few of [choices] worth comparing properly; a shop can have thousands."""
    hits = process.extract(sound(said), sounds, scorer=Indel.normalized_similarity, score_cutoff=0.5, limit=limit)
    return [choices[at] for _, _, at in hits]


_SPOKEN_LETTERS = set(_LETTER_NAMES.values()) | {"jee", "gee", "see", "bee", "dee", "tee", "vee", "ex", "kay", "jay", "kyoo"}


# ---------------------------------------------------------------------------
# Numbers
# ---------------------------------------------------------------------------

_ONES: Dict[str, int] = {}
for _value, _said in {
    0: "zero shunya", 1: "one ek", 2: "two do", 3: "three teen tin", 4: "four char chaar", 5: "five paanch panch",
    6: "six chhe chhah cheh che", 7: "seven saat", 8: "eight aath ath", 9: "nine nau", 10: "ten das dus",
    11: "eleven gyarah gyara", 12: "twelve barah bara baarah", 13: "thirteen terah tera", 14: "fourteen chaudah chauda",
    15: "fifteen pandrah pandra", 16: "sixteen solah sola", 17: "seventeen satrah satra", 18: "eighteen atharah athara",
    19: "nineteen unnis", 20: "twenty bees bis", 21: "ikkis", 22: "bais baais", 23: "teis", 24: "chaubis",
    25: "pachees pachis pacchis", 26: "chabbis", 27: "sattais", 28: "atthais", 29: "untis", 30: "thirty tees tis",
    32: "battis", 35: "paintis", 36: "chhattis", 40: "forty fourty chalis chaalis", 45: "paintalis",
    50: "fifty pachaas pachas", 55: "pachpan", 60: "sixty saath", 65: "painsath", 70: "seventy sattar",
    75: "pachhattar pichattar", 80: "eighty assi", 90: "ninety nabbe", 99: "ninyanve",
}.items():
    for _w in _said.split():
        _ONES[_w] = _value
_HUNDRED = {"hundred", "sau"}
_THOUSAND = {"thousand", "hazaar", "hazar"}
_DOZEN = {"dozen", "darjan", "dozens", "darzan"}
_FRACTIONS = {"dedh": 1.5, "dhai": 2.5, "adhai": 2.5, "sava": 1.25, "half": 0.5, "aadha": 0.5, "adha": 0.5, "aadhi": 0.5}
# Number words that are more often something else: "kar do", "tera", "saath mein".
_DOUBTFUL = {"do", "tera", "saath", "che", "tin", "bara", "sola", "one", "a"}

UNITS = {
    "unit", "units", "pc", "pcs", "piece", "pieces", "pis", "nos", "packet", "packets", "paket", "pack", "packs",
    "box", "boxes", "dabba", "dabbe", "carton", "cartons", "peti", "petiyan", "bori", "bag", "bags", "bottle",
    "bottles", "botal", "kg", "kilo", "kgs", "gram", "litre", "litres", "liter", "liters", "strip", "strips",
    "tin", "tins", "jar", "jars", "bundle", "case", "cases", "crate", "crates", "pouch", "pouches", "sachet",
    "sachets", "dozen", "darjan", "nag", "adad",
}


def _numerals(tokens: List[str], is_name: Any) -> List[str]:
    """Spoken numbers as figures. [is_name] says a word is one of the shop's."""
    out: List[str] = []
    i = 0
    while i < len(tokens):
        t = tokens[i]
        before = out[-1] if out else ""
        after = tokens[i + 1] if i + 1 < len(tokens) else ""
        said = _ONES.get(t)
        doubtful = t in _DOUBTFUL and not (
            after in UNITS or after in _HUNDRED or after in _DOZEN or after in _THOUSAND
            or (is_name(after) and before not in _TAKES_DO)
        )
        if t in _FRACTIONS and (after in _HUNDRED | _THOUSAND | _DOZEN):
            scale = 100 if after in _HUNDRED else 1000 if after in _THOUSAND else 12
            out.append(str(int(_FRACTIONS[t] * scale)))
            i += 2
            continue
        if t in _HUNDRED | _THOUSAND | _DOZEN and not before.isdigit():
            if t in _DOZEN:
                out.append("12")
            else:
                out.append("100" if t in _HUNDRED else "1000")
            i += 1
            continue
        if said is None or doubtful or (is_name(t) and not doubtful and t not in _ONES):
            if t in _DOZEN and before.isdigit():
                out[-1] = str(int(before) * 12)
            else:
                out.append(t)
            i += 1
            continue
        total, i = 0, i
        current = 0
        while i < len(tokens):
            t = tokens[i]
            if t in _ONES and (current == 0 or (current % 10 == 0 and current >= 20 and 0 < _ONES[t] < 10) or current % 100 == 0):
                if current and current % 100 != 0 and _ONES[t] >= 10:
                    break
                current += _ONES[t]
            elif t in _HUNDRED or (t == "so" and 0 < current < 10):
                current = max(1, current) * 100
            elif t in _THOUSAND:
                total += max(1, current) * 1000
                current = 0
            elif t in _DOZEN:
                current = max(1, current) * 12
            else:
                break
            i += 1
        out.append(str(total + current))
    return out


_GIVES = {"do", "de", "dena", "dijiye", "dijie", "diya", "diye", "lo", "dun", "doon"}
# "kar do", "dal do", "de do": here do is "please", never two.
_TAKES_DO = {
    "kar", "de", "dal", "daal", "bata", "dikha", "nikal", "nikaal", "hata", "ghata", "badha", "mangwa", "manga",
    "jod", "chadha", "laga", "rakh", "bhej", "rehne", "jaane", "chhod", "chhor", "bana", "likh", "bech", "bhar", "i",
    "how", "what", "we", "you",
}


# ---------------------------------------------------------------------------
# Words for the same thing
# ---------------------------------------------------------------------------

SAME: Tuple[Tuple[str, ...], ...] = tuple(
    tuple(group.split())
    for group in (
        "salt namak", "milk doodh dudh", "sugar cheeni chini shakkar sakkar", "rice chawal chaval", "oil tel",
        "butter makhan makkhan", "curd dahi yogurt", "tea chai chaipatti chaypatti", "soap sabun", "water pani paani jal",
        "egg eggs anda ande", "potato aloo aalu", "onion pyaz pyaaz", "tomato tamatar", "chilli mirchi mirch chili",
        "turmeric haldi", "cumin jeera zeera", "coriander dhaniya", "flour atta aata", "gramflour besan",
        "semolina sooji suji rava", "biscuit biscuits biskut biskit", "bread pav doubleroti", "cheese paneer",
        "matchbox machis", "agarbatti incense dhoop", "toothpaste manjan dantmanjan", "broom jhadu", "medicine dawai dawa",
        "notebook copy kaapi", "candle mombatti", "detergent surf washingpowder", "noodles noodle", "lentil dal daal",
        "jaggery gud gur", "peanut moongfali mungfali", "honey shahad", "spice masala", "coffee kaafi", "cloth kapda",
        "shampoo shampu", "chips chipps", "namkeen bhujia", "brush brus", "cream malai",
    )
)
_SAME: Dict[str, Set[str]] = defaultdict(set)
for _group in SAME:
    for _w in _group:
        _SAME[_w] |= set(_group) - {_w}

# Recognisers write these for short words of ours. Whole phrases, because on
# their own most of them are perfectly good words.
_REPAIRS: Tuple[Tuple[str, str], ...] = (
    (r"\bchai (?:patti|pati|ki patti)\b", "chai"),
    (r"\b(?:lo|loo|loh|law|laws|lou|loan|slow|love) (stocks?|stalks?|stuck|stok|stokes?|items?)\b", r"low \1"),
    (r"\brunning (?:lo|loo|loh|law|laws|lou|love|load|long)\b", "running low"),
    (r"\bout (?:off|of) (?:stalks?|stuck|stok|stop|talk)\b", "out of stock"),
    (r"\b(low|my|the|ka|full|total|dead) (?:stalks?|stuck|stok|stokes?|stalk's)\b", r"\1 stock"),
    (r"\bwho(?: s)?(?: all)?(?: (?:owns|own|oh|ohs|o|owned|was|knows|does|os|uses))? (?:me|my) (?=money|paisa|payment)", "who owes me "),
    (r"\b(?:over ?do|over ?view|overdew) (payments?|bills?|invoices?)\b", r"overdue \1"),
    (r"\bbest (?:sailor|sailors|saler|salers|cellar|cellars|sela|celler)\b", "best seller"),
    (r"\b(?:re ?ordar|re ?odor|reader) (list|karo|karna)\b", r"reorder \1"),
    (r"\bexpir(?:e|y|ing|ee) (?:sun|some)\b", "expiring soon"),
    (r"\b(baaki|baki|kitna|kitni|kitne|kya|rate|price|stock) he\b", r"\1 hai"),
    (r"\b(?:prize|prise|prais|prays)\b", "price"),
    (r"\b(?:odor|odar|ordar|oder|aurder)\b", "order"),
    (r"\b(?:aid|aed|edd|ed|ad|and) (?=\d)", "add "),
    # "Do char piece" is a few, not two and not four.
    (r"\b(?:do|2) (?:teen|3|char|chaar|4)\b(?= (?:hi )?(?:piece|pieces|pcs|packet|packets|nag)\b.*\b(?:bach|reh|rah)\w*)", "thode"),
    # "At bees maggi" is an add. "Sell Maggi at 15" is a price.
    (r"^((?:(?!\b(?:sell\w*|sale|rate|price|cost|mrp|bech\w*|put|keep|set|make|from now)\b).)*)\bat (?=\d)", r"\1add "),
    (r"\b(?:aid|aed|edd|ed|ad|ead) (kar\w*)\b", r"add \1"),
    (r"\b(?:stok|stalks?|stoke)\b", "stock"),
    (r"\bkaha\b", "kahan"),
    (r"\baj\b", "aaj"),
    (r"\bsel (?=kitn|hui|ka\b|ki\b|bata)", "sale "),
    (r"\bret\b", "rate"),
    (r"\b(?:rupaye|rupay|rupaya|rupya|rupiya|rupe|rupai)\b", "rupees"),
    (r"\b(?:hisab|hisaab|hisaap)\b", "hisaab"),
)
_COMPILED_REPAIRS = [(re.compile(p), r) for p, r in _REPAIRS]


# Brands made of everyday words. Someone asking for Dairy Milk wants the
# chocolate, and a shop without it must not be offered its litre of milk.
BRANDS: Tuple[Tuple[str, ...], ...] = tuple(
    tuple(name.split())
    for name in (
        "dairy milk", "milky bar", "milk maid", "milk bikis", "milk rusk", "milk shake", "butter milk", "butter scotch",
        "peanut butter", "coconut oil", "coconut water", "rose water", "ice cream", "cold cream", "face cream", "tea tree",
        "rice bran", "sugar free", "bread crumbs", "salt lassi", "hair oil", "soap case", "tooth brush", "corn flour",
    )
)


# ---------------------------------------------------------------------------
# What words are for
# ---------------------------------------------------------------------------

_LEAVE = set(
    """
    wala wale wali vala vali vaala lo le lena dijiye dijie karke raha gaya gayi gaye hua hue hui diya diye liya kuch thoda
    thode aur bhi phir fir ab to toh na nahi nahin nai no not yes ok haan han ha haa ji sir madam boss bro dost didi bhaiya
    bacha bache bachi bacche left remaining more extra another instead actually only just please matlab yani i'm im ive
    today yesterday aaj kal parso morning evening subah shaam customer supplier hoga honge hogi chahiye chaiye chahie
    ke ki ka ko se mein me main pe par tak wahan yahan idhar udhar ek baar jaldi abhi turant kripya zara jara mat rehne cancel
    confirm done bilkul theek thik sahi galat correct right wrong pehla pehle doosra dusra teesra first second third last
    bare baare because since don dont can't cannot let's gone came come comes coming going went put take took bring sent send get got make
    made keep kept want wants wanted use used aa ga ve ll hasn haven isn aren wasn doesn didn won wouldn couldn shouldn
    """.split()
)

# How people greet, thank and scold. Nothing in there needs correcting.
_LEAVE |= {
    w
    for name, phrases in vars(conversation).items()
    if name.isupper() and isinstance(phrases, (set, tuple, frozenset))
    for phrase in phrases if isinstance(phrase, str)
    for w in words(phrase)
} | {"dumb", "stupid", "useless", "bekaar", "bakwas", "pagal", "business", "grow", "growth", "badhaun", "dhandha", "kamai"}
# A yes or a no is never a near miss for something else. "Pakka" became
# "packet" once, and the order it was confirming was dropped.
_LEAVE |= pending._YES | pending._NO | {"ekdum"}
# Money words, so that "kiraya" is rent and not a near miss for something else.
_LEAVE |= {w for *_, pattern in (*actions._EXPENSE_HEADS, *actions._METHODS) for w in re.findall(r"[a-z]{3,}", pattern)}
_LEAVE |= set(
    """
    remind reminder reminders message bhejo bhej yaad dila dilao dilwao credit limit udhaar udhar jama received collected
    cleared settled pura poora full kiraya bijli petrol diesel tankhwa pagaar kharch kharcha bhada naam phone mobile
    category supplier customer party invoice bill bills billing banao bana create damage kharab toota toot gaya expired
    percent badhao ghatao hisaab khata paise paisa rupees rupaye lakh hazaar crore
    """.split()
)

# How each kind of change is said. Shared with ``stock_talk``.
VERBS: Dict[str, str] = {
    "order": (
        r"(?:re ?)?order(?:ed|ing)?|mangwa\w*|mangao|manga(?= (?:do|lo|le|de|lena|dena|na))|mangana|mangani|mangane"
        r"|purchase|buy|kharid\w*|khareed\w*"
    ),
    "out": (
        r"remove[ds]?|deduct(?:ed)?|reduce[ds]?|subtract|minus|less|take out|taken out|took out|sold|sell"
        r"|nik[a]+l\w*|hata\w*|ghata\w*|kam(?= (?:kar|karo|karna|karni|karne|kardo|ho))|bik(?: \w+)?(?= ?(?:$|gay|ga|hai|hain))"
        r"|bike|bika|biki|bech\w*|becha|beche|gaye bik|damaged"
    ),
    "in": (
        r"add(?:ed|ing)?|jod\w*|badha\w*|badhao|chadha\w*|charha\w*|d[a]+l(?:o|a|na|ni|ne|iye|e|i)|d[a]+l(?= (?:do|de|dena|dijiye|diya|diye|dena|lo))"
        r"|laga(?= (?:do|de|dena|diya))|rakh(?= (?:do|de|dena|diya))|bhar(?= (?:do|de|dena|diya))"
        r"|aa ?gay\w*|aa ?ga(?:ya|ye|yi)|aay[aei]\w*|aaye|aaya|aayi|aye|receiv(?:e|ed)|got|came|come|put|plus|increase[ds]?|restock(?:ed)?"
        r"|top up|mila|mile|mili"
    ),
}
_VERB_WORDS = {
    w for w in """
    add added order ordered reorder mangwa mangwao mangwana mangwani mangwado mangao manga mangana mangani purchase buy
    kharid kharido khareed kharidna remove removed deduct deducted reduce reduced subtract minus less sold sell nikal nikalo
    nikaal nikaalo nikalna nikaalna nikale nikala hata hatao hatana ghata ghatao ghatana kam bik bika bike biki bech becha beche
    bechna jod jodo jodna badha badhao badhana chadha chadhao chadhana daalo dalo daal daalna dalna dala daala laga lagao rakh rakho
    bhar bharo aaya aaye aayi aya aye ayi received receive plus increase increased restock restocked mila mile mili
    damaged karo karna karni kar kardo kardena karke kijiye karwa karwao dena dedo
    """.split()
}
_ASKING = re.compile(
    r"^(?:how|what|whats|which|who|whom|whose|why|when|where|is|are|do i|do we|did|does|has|have|should|kyu\w*|kaun\w*|kab)\b"
    r"|\b(?:kais[aei]|kya|kitn\w*|kaun\w*|kon ?s[aei]|kyu\w*|kyon|kab|kaha\w*|how many|how much|kis\w*)\b"
)


# Every ordinary word Nova knows, for one that arrives slightly off.
_ORDINARY = sorted(
    w for w in planner._NEUTRAL | planner._DOMAIN | _VERB_WORDS | _LEAVE | UNITS if len(w) >= 4
)
_ORDINARY_SOUNDS = [sound(w) for w in _ORDINARY]


@lru_cache(maxsize=1)
def language_words() -> frozenset:
    """Every word in the example sentences of ``meanings.txt``.

    Words people use to talk about a shop. One of them said clearly is itself:
    "kitne tarah ke" has no Toor Dal in it, nor "paise de" a Good Day.
    """
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "meanings.txt")
    with open(path, encoding="utf-8") as handle:
        lines = [line for line in handle if not line.startswith(("[", "#"))]
    said = re.sub(r"\{\w\}", " ", " ".join(lines))
    return frozenset(w for w in words(latin(said)) if not w.isdigit())


@lru_cache(maxsize=8000)
def ordinary(token: str) -> str:
    """The everyday word [token] is a misspelling of, or ""."""
    if len(token) < 4 or token[:1].isdigit() or token in language_words():
        return ""
    best = max(((alike(token, w), w) for w in _closest(token, _ORDINARY, _ORDINARY_SOUNDS, 6)), default=(0.0, ""))
    return best[1] if best[0] >= 0.88 else ""


def is_question(text: str) -> bool:
    return bool(_ASKING.search(text))


# ---------------------------------------------------------------------------
# This shop's names, by sound
# ---------------------------------------------------------------------------

@dataclass
class Named:
    """A stretch of the sentence that names something this shop has."""

    start: int                                # token span, end exclusive
    end: int
    products: List[ProductFact]
    score: float
    # The catalogue's own word for it, when it could be several products.
    word: str = ""

    @property
    def product(self) -> Optional[ProductFact]:
        return self.products[0] if len(self.products) == 1 else None


# Below this a word is not the shop's word, however much one might like it to be.
MIN_ALIKE = 0.76
MIN_ALIKE_SHORT = 0.84
MIN_COVER = 0.78


_COUNTING = dict(zip("0123456789", "zero one two three four five six seven eight nine".split()))


class Ear:
    """Knows how everything in one shop is pronounced."""

    def __init__(self, graph: KnowledgeGraph):
        self.graph = graph
        self.facts = graph.facts
        # word -> products whose name has it; pairs run together for names a
        # recogniser splits ("call gate") or a person joins ("goodday").
        self.words: Dict[str, List[ProductFact]] = defaultdict(list)
        self.joined: Dict[str, Tuple[Tuple[str, ...], List[ProductFact]]] = {}
        self.name_words: Dict[str, List[str]] = {}
        for p in self.facts.products:
            name = [w for w in words(p.name) if not _is_size(w)]
            self.name_words[p.id] = name
            for w in dict.fromkeys(name):
                self.words[w].append(p)
            for a, b in zip(name, name[1:]):
                spoken = _LETTER_NAMES.get(b, b) if len(b) == 1 else b
                owners = self.joined.setdefault(a + spoken, ((a, b), []))[1]
                if p not in owners:
                    owners.append(p)
        # Names with a number inside, whole: "Maggi 2-Minute Noodles", "7up",
        # "Pan 40 Tablet". Longest first.
        self.numbered: List[Tuple[Tuple[str, ...], ProductFact]] = []
        for p in self.facts.products:
            whole = words(p.name)
            core = list(whole)
            while len(core) > 1 and re.fullmatch(r"\d+[a-z]+", core[-1]):
                core.pop()                        # the 70g on the end, which people leave out
            for said in dict.fromkeys((tuple(whole), tuple(core), naming.core(p.name))):
                if any(w[:1].isdigit() for w in said) and any(re.search("[a-z]", w) for w in said):
                    self.numbered.append((said, p))
        self.numbered.sort(key=lambda row: -len(row[0]))
        # Long names, whole. "(Sage)" on the end is all that tells one pen from another.
        self.entire: Dict[Tuple[str, ...], List[ProductFact]] = defaultdict(list)
        for p in self.facts.products:
            whole = tuple(words(p.name))
            if len(whole) >= 4:
                self.entire[whole].append(p)
        self._longest = max(map(len, self.entire), default=0)
        # Names with nothing but everyday words in them: "The Power", "What If".
        # Said whole, and where a name belongs, they are that name.
        self.plain: Dict[Tuple[str, ...], List[ProductFact]] = defaultdict(list)
        for p in self.facts.products:
            core = naming.core(p.name)
            if all(naming.is_everyday(w) or w.isdigit() for w in core):
                self.plain[core].append(p)
                if len(core) > 2 and core[0] in {"the", "a", "an"}:
                    self.plain[core[1:]].append(p)
        self._longest_plain = max(map(len, self.plain), default=0)
        self._beside = {p.id: naming.pairs(words(p.name)) for p in self.facts.products}
        self._all_beside = {pair for beside in self._beside.values() for pair in beside}
        self.groups = {n.lower() for n in (*graph.categories, *graph.locations, *graph.suppliers) if len(words(n)) == 1}
        self.codes = {str(p.barcode).lower(): p for p in self.facts.products if p.barcode}
        self.vocabulary = [w for w in self.words if len(w) > 2]
        self._sounds = [sound(w) for w in self.vocabulary]
        self._joined = list(self.joined)
        self._joined_sounds = [sound(j) for j in self._joined]
        self.other_names = {
            w for name in (*graph.categories, *graph.suppliers, *graph.locations, *graph.invoices) for w in words(name)
        }
        # People and places. "Traders" and "Store" say what kind of business it
        # is, so nobody is recognised by them.
        self._others = sorted(
            w for w in self.other_names if len(w) > 2 and w not in _BUSINESS_SUFFIX and w not in COMMON_WORDS
        )
        self._other_sounds = [sound(w) for w in self._others]
        self._near: Dict[str, List[Tuple[str, float]]] = {}
        self._pairs: Dict[Tuple[str, str], List] = {}

    def known(self, token: str) -> bool:
        """A word Nova already understands, whoever's shop it is."""
        return (
            token in planner._NEUTRAL or token in planner._DOMAIN or token in _LEAVE or token in _VERB_WORDS
            or token in UNITS or token in COMMON_WORDS or token in self.other_names or token[:1].isdigit()
        )

    def somebody(self, token: str) -> str:
        """The customer, supplier or shelf [token] sounds like, or ""."""
        if len(token) < 4 or self.known(token):
            return ""
        best = max(((alike(token, w), w) for w in _closest(token, self._others, self._other_sounds, 6)), default=(0.0, ""))
        return best[1] if best[0] >= (0.8 if len(sound(token)) > 4 else 0.85) else ""

    def near(self, token: str) -> List[Tuple[str, float]]:
        """The shop's words [token] could be, with how well each fits."""
        cached = self._near.get(token)
        if cached is not None:
            return cached
        found: Dict[str, float] = {}
        if token in self.words:
            found[token] = 1.0
        singular = token[:-1] if len(token) > 3 and token.endswith("s") else token + "s"
        if singular in self.words:
            found[singular] = 0.99
        for other in _SAME.get(token, ()):
            if other in self.words:
                found.setdefault(other, 0.97)
        if not found and not self.known(token) and len(token) > 1 and token not in language_words():
            floor = MIN_ALIKE if len(sound(token)) > 4 else MIN_ALIKE_SHORT
            for word in _closest(token, self.vocabulary, self._sounds):
                score = alike(token, word)
                if score >= floor:
                    found[word] = score
            if not found:
                # "chinni", "namaq": a Hindi name, itself misheard.
                for other, same in _SAME.items():
                    if alike(token, other) >= 0.9:
                        for word in same:
                            if word in self.words:
                                found[word] = 0.9
        result = sorted(found.items(), key=lambda kv: -kv[1])[:8]
        if len(self._near) < 4000:
            self._near[token] = result
        return result

    def _joins(self, token: str) -> bool:
        """Whether [token] can be half of a name, rather than a word in between."""
        return token in self.words or not (
            token in planner._NEUTRAL or token in _LEAVE or token in _VERB_WORDS or token in UNITS
        )

    def near_pair(self, first: str, second: str) -> List[Tuple[Tuple[str, ...], List[ProductFact], float]]:
        """Names two tokens make together: "call gate", "haldi ram", "parlay ji"."""
        letter = second in _SPOKEN_LETTERS
        if len(first) < 2 or len(second) < 2 and not letter:
            return []
        if not self._joins(first) or not (letter or self._joins(second)):
            return []
        if all(naming.is_everyday(w) or w not in self.words and self.known(w) for w in (first, second)):
            return []                             # "money is" is not half of Money Talks
        cached = self._pairs.get((first, second))
        if cached is not None:
            return cached
        said = first + second
        out = []
        for joined in _closest(said, self._joined, self._joined_sounds):
            parts, products = self.joined[joined]
            if letter and not self._joins(second) and len(parts[-1]) > 1:
                continue                          # "ji" is only a G where the name has one
            if any(w in naming.GLUE and w != part for w, part in ((first, parts[0]), (second, parts[-1]))):
                continue                          # the "of" of "price of atomic" is not a sound in a name
            if first in naming.GLUE and second in self.words and second != parts[-1]:
                continue                          # and "of dot" is not "of d..." when there is a Dot
            score = alike(said, joined)
            if letter and second in self.words and len(parts[-1]) == 1:
                score -= 0.05                     # "rustic tea" is tea before it is a T
            if score >= MIN_ALIKE:
                out.append((parts, products, score))
        if not letter and not {first, second} & naming.GLUE:
            for word in _closest(said, self.vocabulary, self._sounds):
                if word in (first, second):
                    continue                      # one half said it already; the other says something else
                score = alike(said, word)
                if len(word) >= 5 and score >= 0.8:
                    out.append(((word,), self.words[word], score))
        result = sorted(out, key=lambda row: -row[2])[:6]
        if len(self._pairs) < 4000:
            self._pairs[(first, second)] = result
        return result

    # ------------------------------------------------------------------

    def products_in(self, tokens: Sequence[str]) -> List[Named]:
        """Every product a sentence names, best reading of it as a whole."""
        n = len(tokens)
        tokens = list(tokens)
        for i, t in enumerate(tokens):
            # The "one" of "One of Us Is Lying" came in as a number.
            word = _COUNTING.get(t)
            if not word or i + 1 < n and tokens[i + 1] in UNITS:
                continue

            def beside(w: str) -> bool:
                return i + 1 < n and (w, tokens[i + 1]) in self._all_beside or i > 0 and (tokens[i - 1], w) in self._all_beside

            if beside(word) and not beside(t):
                tokens[i] = word
        said = list(tokens)
        codes = [
            Named(i, i + 1, [self.codes[t]], 1.0) for i, t in enumerate(tokens)
            if t in self.codes and not (t.isalpha() and t in self.words)
        ]
        if codes:
            return codes                          # a barcode, read out or tapped
        whole = self._whole_names(tokens)
        inside = {i for named in whole for i in range(named.start, named.end)}
        # "Dal do" is an instruction; "toor dal" is lunch.
        tokens = [
            "#" if i in inside or t in {"dal", "daal"} and i + 1 < n and tokens[i + 1] in _GIVES else t for i, t in enumerate(tokens)
        ]
        for at in self.brands_not_sold(tokens):
            tokens[at] = "#"
        single = [self.near(t) if t.isalpha() else [] for t in tokens]
        # A word that is also ordinary language only counts beside a real name.
        solid = [
            bool(hits) and not (self.known(tokens[i]) and tokens[i] not in _SAME and tokens[i] not in self.words)
            and not (tokens[i] in planner._NEUTRAL or tokens[i] in _LEAVE or tokens[i] in _VERB_WORDS or tokens[i] in COMMON_WORDS)
            and not naming.is_everyday(tokens[i])
            for i, hits in enumerate(single)
        ]
        best: List[Tuple[float, List[Named]]] = [(0.0, [])] * (n + 1)
        for end in range(1, n + 1):
            best[end] = best[end - 1]
            for size in range(1, min(6, end) + 1):
                start = end - size
                named = self._read(tokens, start, end, single, solid)
                if named is None:
                    continue
                weight = sum(max(2, len(t)) for t in tokens[start:end]) * named.score - 1.0
                total = best[start][0] + weight
                if total > best[end][0]:
                    best[end] = (total, best[start][1] + [named])
        found = sorted([*whole, *best[n][1]], key=lambda named: named.start)
        return self._with_their_kind(self._rejoined(self._numbered_off(found, said), said), said)

    def _numbered_off(self, names: List[Named], tokens: Sequence[str]) -> List[Named]:
        """"PVC pipe 2 kitna hai" is the two inch one, of the three there are."""
        counted = sum(t.isdigit() for t in tokens)
        doing = any(t in _VERB_WORDS for t in tokens)
        out: List[Named] = []
        for named in names:
            at = named.end
            if len(named.products) > 1 and at < len(tokens) and tokens[at].isdigit() and (counted > 1 or not doing):
                pair = (tokens[at - 1], tokens[at])
                these = [p for p in named.products if pair in self._beside[p.id]]
                if these and len(these) < len(named.products):
                    said = tokens[named.start : at + 1]
                    word = naming.shared([p.name for p in these], said) if len(these) > 1 else ""
                    named = Named(named.start, at + 1, these, named.score, word or " ".join(said))
            out.append(named)
        return out

    def _whole_names(self, tokens: Sequence[str]) -> List[Named]:
        """Names said in full whose own number would otherwise be taken for a quantity."""
        found: List[Named] = []
        taken: Set[int] = set()
        for size in range(min(self._longest, len(tokens)), 3, -1):
            for at in range(len(tokens) - size + 1):
                named = self.entire.get(tuple(tokens[at : at + size]))
                if named and not taken & set(range(at, at + size)):
                    found.append(Named(at, at + size, named, 1.0, " ".join(tokens[at : at + size])))
                    taken |= set(range(at, at + size))
        for name, _ in self.numbered:
            for at in range(len(tokens) - len(name) + 1):
                span = range(at, at + len(name))
                if tuple(tokens[at : at + len(name)]) != name or taken & set(span):
                    continue
                products = [p for said, p in self.numbered if said == name]
                found.append(Named(at, at + len(name), list({p.id: p for p in products}.values()), 1.0))
                taken |= set(span)
        for size in range(min(self._longest_plain, len(tokens)), 0, -1):
            for at in range(len(tokens) - size + 1):
                span = range(at, at + size)
                named = self.plain.get(tuple(tokens[at : at + size]))
                if named and not taken & set(span) and naming.meant(tokens, at, at + size, named[0].name):
                    found.append(Named(at, at + size, named, 1.0, " ".join(tokens[at : at + size])))
                    taken |= set(span)
        return found

    def _rejoined(self, names: List[Named], tokens: Sequence[str]) -> List[Named]:
        """"Maggi 2 minute" is one mention. Split at its number it became two, and
        the quantity was counted for each."""
        out: List[Named] = []
        for named in names:
            last = out[-1] if out else None
            if last is not None:
                between = tokens[last.end : named.start]
                ids = {p.id for p in named.products}
                both = [
                    p for p in last.products
                    if p.id in ids and all(t in words(p.name) for t in between)
                ]
                if both and all(t[:1].isdigit() for t in between):
                    out[-1] = Named(last.start, named.end, both, min(last.score, named.score), last.word)
                    continue
            out.append(named)
        return out

    def _with_their_kind(self, names: List[Named], tokens: Sequence[str]) -> List[Named]:
        """"Good Day biscuit" is one thing: a name, and what sort of thing it is."""
        out: List[Named] = []
        for named in names:
            last = out[-1] if out else None
            if last is not None and last.end == named.start:
                for one, kind, at in ((last, named, named.start), (named, last, last.start)):
                    if kind.end - kind.start != 1 or tokens[at] in {w for p in one.products for w in self.name_words[p.id]}:
                        continue
                    if all(
                        any(alike(tokens[at], w) >= 0.9 for w in words(p.category or "")) for p in one.products
                    ):
                        out[-1] = Named(last.start, named.end, one.products, one.score, one.word)
                        break
                else:
                    out.append(named)
                continue
            out.append(named)
        return out

    def brands_not_sold(self, tokens: Sequence[str]) -> List[int]:
        """Positions of the words of a well-known brand this shop does not keep."""
        found: List[int] = []
        for brand in BRANDS:
            for at in range(len(tokens) - len(brand) + 1):
                if tuple(tokens[at : at + len(brand)]) == brand and not any(
                    set(brand) <= set(name) or "".join(brand) in name for name in self.name_words.values()
                ):
                    found += range(at, at + len(brand))
        return found

    def _read(self, tokens, start, end, single, solid) -> Optional[Named]:
        span = range(start, end)
        if any(tokens[i].isdigit() for i in span):
            return None
        scores: Dict[str, List[float]] = {}
        by_id: Dict[str, ProductFact] = {}
        pairs: Dict[int, List] = {}
        for i in range(start, end - 1):
            if tokens[i + 1].isdigit():
                continue
            hits = self.near_pair(tokens[i], tokens[i + 1])
            if hits:
                pairs[i] = hits
        certain = any(solid[i] for i in span) or bool(pairs)
        if not certain and not (end - start > 1 and all(tokens[i] in self.words for i in span)):
            return None
        if tokens[start] in naming.GLUE and tokens[end - 1] in naming.GLUE:
            return None
        size = end - start
        if size == 1 and (tokens[start] in self.groups or len(tokens[start]) == 1):
            # "Dairy" is the shelf before it is Mother Dairy, and the g of
            # "Sharma g" is not the G of Parle-G.
            return None
        glue = [i for i in span if tokens[i] in naming.GLUE]
        for i in span:
            if i in glue:
                continue
            for word, score in single[i]:
                for p in self.words[word]:
                    by_id[p.id] = p
                    row = scores.setdefault(p.id, [0.0] * size)
                    row[i - start] = max(row[i - start], score)
        for i, hits in pairs.items():
            for _, products, score in hits:
                for p in products:
                    by_id[p.id] = p
                    row = scores.setdefault(p.id, [0.0] * size)
                    if score * 2 > row[i - start] + row[i + 1 - start]:
                        row[i - start] = max(row[i - start], score)
                        row[i + 1 - start] = max(row[i + 1 - start], score)
        for i in glue:
            # "The" counts where the name has it, beside the word it is beside.
            for pid, row in scores.items():
                beside = self._beside[pid]
                if any(
                    0 <= j < len(tokens) and pair in beside
                    for j, pair in ((i - 1, (tokens[i - 1], tokens[i])), (i + 1, (tokens[i], tokens[min(i + 1, len(tokens) - 1)])))
                ) or tokens[i] in self.name_words[pid] and any(j in span and single[j] and tokens[j] not in self.words for j in (i - 1, i + 1)):
                    row[i - start] = 1.0
        if not scores:
            return None
        if not certain:
            # Words anybody might say. Enough of them, side by side as in the
            # name and where a name belongs, are that name.
            scores = {pid: row for pid, row in scores.items() if naming.meant(tokens, start, end, by_id[pid].name)}
            if not scores:
                return None
        # Beside a word that is certain, a mangled one gets the benefit of the
        # doubt: "party ji biscuit" can only be one biscuit.
        loose = [i for i in span if not single[i] and tokens[i].isalpha() and not self.known(tokens[i])]
        if loose and len(scores) <= 60:
            for pid, row in scores.items():
                if max(row) >= 0.97:
                    for i in loose:
                        fit = max((alike(tokens[i], w) for w in self.name_words[pid]), default=0.0)
                        row[i - start] = max(row[i - start], fit)
        weights = [max(2, len(tokens[i])) for i in span]
        total = sum(weights)

        def cover(row: List[float]) -> float:
            # Every word of the span has to earn its place in it.
            return 0.0 if min(row) < 0.45 else sum(w * s for w, s in zip(weights, row)) / total

        if size == 1 and tokens[start] not in self.words:
            # One inexact word has to be what the thing is called, not a detail
            # of it: "Frooti" is not the fruit in Mixed Fruit Jam.
            for pid, row in scores.items():
                name = self.name_words.get(pid) or [""]
                if row[0] < 0.97 and alike(tokens[start], name[0]) < row[0]:
                    row[0] -= 0.18
        ranked = sorted(((cover(row), pid) for pid, row in scores.items()), reverse=True)
        top = ranked[0][0]
        if top < MIN_COVER:
            return None
        close = [by_id[pid] for score, pid in ranked if top - score < 0.035]
        close.sort(key=lambda p: p.name)
        if len(close) > 1:
            # Said just as it is written on one of them.
            exact = [p for p in close if self.name_words[p.id] == list(tokens[start:end])]
            close = exact if len(exact) == 1 else close
        word = ""
        if len(close) > 1:
            heard = [w for i in span for w, _ in single[i][:1]]
            word = naming.shared([p.name for p in close], heard)
            if any(w not in word.split() for w in heard if w not in naming.GLUE):
                word = " ".join(heard)            # "rustic tea": a tea cup, and a tray for tea
            word = word or next(
                (w for i in span for w, _ in single[i][:1] if len(self.words[w]) >= len(close)), ""
            )
        return Named(start, end, close, top, word)


def _is_size(word: str) -> bool:
    """"70g", "1kg", "750ml", "5": how much is in the packet, not what it is."""
    return word[:1].isdigit()


def ear_for(facts: Any) -> Ear:
    """The ear for a snapshot, built once and kept with it."""
    cached = getattr(facts, "_ear", None)
    if cached is None:
        cached = Ear(graph_for(facts))
        try:
            facts._ear = cached
        except Exception:
            pass
    return cached


# ---------------------------------------------------------------------------
# Listening
# ---------------------------------------------------------------------------

@dataclass
class Heard:
    """One sentence, understood."""

    said: str                                     # as it arrived
    text: str                                     # as Nova reads it
    tokens: List[str] = field(default_factory=list)
    names: List[Named] = field(default_factory=list)
    # Share of the sentence that means something to Nova, 0 to 1.
    clear: float = 0.0

    @property
    def changed(self) -> bool:
        return self.said != self.text


def plain(text: str) -> str:
    """Script, spelling and numbers settled, before any shop's names."""
    return " ".join(_plain_tokens(text, lambda w: False))


def _plain_tokens(text: str, is_name: Any) -> List[str]:
    line = " ".join(words(latin(text)))
    for pattern, right in _COMPILED_REPAIRS:
        line = pattern.sub(right, line)
    tokens = _numerals(line.split(), is_name)
    line = " ".join(tokens)
    # A second pass: "at bees maggi" only looks like "at 20" once 20 is a number.
    for pattern, right in _COMPILED_REPAIRS:
        line = pattern.sub(right, line)
    return line.split()


def listen(text: str, facts: InventoryFacts, alternatives: Iterable[str] = ()) -> Heard:
    """The most sensible reading of what was said.

    [alternatives] are the recogniser's other guesses, best first. It ranks them
    knowing the language; the one that makes sense *in this shop* wins.
    """
    ear = ear_for(facts)
    tries = [text, *[a for a in alternatives if a and a.strip()]][:6]
    heard = [_hear(t, ear) for t in tries]
    best = max(range(len(heard)), key=lambda i: heard[i].clear - 0.02 * i)
    return heard[best]


_SPENDING = re.compile(r"\b(?:kharch\w*|expenses?|spent|kiraya|rent)\b")

# Questions are read by the planner, which knows fewer ways of putting things.
_ASKED = [
    (re.compile(p, re.IGNORECASE), r)
    for p, r in (
        # Running out, as opposed to gone.
        (r"\bkhat(?:a)?m hone (?:wal\w*|ko|ja rah\w*)\b|\bkhatam ho rah\w*\b|\bkam (?:ho rah\w*|bach(?!t)\w*|pad\w*)\b", "running low"),
        (r"\bkitn[aei] din (?:(?:tak|aur|or) )*chal\w*\b", "days of cover"),
        (r"\bbach(?:a|i|e|ha|hi|he)(?: hua| hui| hue)?\b", "left"),
        (r"\bsabse kam (?:kya )?bik\w*\b", "slowest selling"),
        # Who owes, asked without a name. Before the ones about somebody.
        (r"\b(?:kis ?(?:kis )?(?:se|ka|ke|ki|ko|ne)|kisse|kiska|kiske|kisne|kaun(?: kaun)?|kin ?(?:logon )?se) (?:kitn[aei] )?"
         r"(?:(?:paisa|paise|payment|udhaa?r|baa?ki|hisaa?b) )+(?:nahi (?:diya|diye|aaya)|(?:lena|lene|leni|dena|baa?ki|pending|bacha|rukaa?)\b(?: (?:hai|hain))?|hai|hain)",
         "who owes me money"),
        (r"\b(?:kis ?(?:kis )?(?:ne|ka)|kisne|kiska) (?:udhaa?r|baa?ki) (?:li\w+|hai|hain|chal\w*(?: rah\w*)?(?: hai)?)\b", "who owes me money"),
        # What somebody owes.
        (r"\b(?:ne )?kitn[ae] (?:paisa |paise )?(?:dena|dene|lena|lene|chukana)\b", "kitna baki"),
        (r"\b(?:hisaa?b|khata|udhaa?ri|lena dena)\b", "baki"),
        (r"\bke b[a]+re (?:mein|me|main)\b", ""),
        # What it all comes to.
        (r"\b(?:total |mera |mere |pura |poora |saara |sara )*(?:stock|maal|saman) kitn[ei] ka\b", "total stock value"),
        (r"\b(?:kya|what) mangwan\w*\b", "kya order karna"),
        (r"\b(?:kaun ?s[aei]|kon ?s[aei]) (?:cheez|chiz|saman|maal|item)\b", "which product"),
        (r"\b(?:packets?|pakets?|bottles?|botal|dabba|dabbe|peti|bori|bags?|cartons?|pouch(?:es)?|nag|adad)\b", "units"),
        (r"\b(?:ch(?:ee|i)z(?:e[in]*)?)\b", "product"),
    )
]
# Said with every sentence and changing none of them.
_FILLER = set(
    """
    chahiye chaiye chahie padega padegi padenge paas apne apna apni zara jara boss bro dost didi bhaiya sir madam yaar
    kripya arre na toh phir matlab yani hoga hogi honge turant bhi please zaroor sach dekho suno acha accha haan ab
    """.split()
)


def _plainly_asked(line: str) -> str:
    """A question with its asides left out, for a reader that takes every word seriously."""
    asked = line
    for pattern, plainly in _ASKED:
        asked = pattern.sub(plainly, asked)
    kept = [w for w in asked.split() if w.lower().strip(",?!.") not in _FILLER]
    # "Haan" on its own is a whole reply, not an aside.
    return " ".join(kept) if len(kept) >= 2 else asked


def _hear(text: str, ear: Ear) -> Heard:
    said = (text or "").strip()
    # "I" is in the title of a book, and still not what "do" counts in "do i have".
    tokens = _plain_tokens(
        said, lambda w: bool(w) and w not in naming.GLUE and (w in ear.words or bool(not ear.known(w) and ear.near(w)))
    )
    if not tokens:
        return Heard(said, said)
    # "Chai pe 50 kharch hue" is about the money, whatever the shop sells.
    names = [] if _SPENDING.search(" ".join(tokens)) else ear.products_in(tokens)
    named = {i for n in names for i in range(n.start, n.end)}
    named.update(ear.brands_not_sold(tokens))     # said correctly, just not kept here
    for i, t in enumerate(tokens):
        if t in {"g", "jee", "gee"} and i and i not in named and tokens[i - 1].isalpha():
            tokens[i] = "ji"                      # "Sharma g"
    corrected = [
        t if i in named or ear.known(t) or t in ear.words or t in language_words() else ordinary(t) or ear.somebody(t) or t
        for i, t in enumerate(tokens)
    ]
    covered: Dict[int, float] = {i: n.score for n in names for i in range(n.start, n.end)}
    weight = explained = 0.0
    for i, t in enumerate(corrected):
        size = max(2, len(t))
        weight += size
        explained += size * (covered.get(i) or (1.0 if ear.known(t) else 0.0))
    # (first token, end, what it should say)
    fixes = [(i, i + 1, t) for i, t in enumerate(corrected) if t != tokens[i]]
    for n in names:
        right = n.product.name if n.product is not None else n.word
        if right and " ".join(tokens[n.start : n.end]) != " ".join(words(right)):
            fixes.append((n.start, n.end, right))
    line = _put_right(said, tokens, sorted(fixes))
    asked = " ".join(corrected)
    if is_question(asked) or re.search(r"\b(?:hisaab|khata|dikha\w*|bata\w*)\b", asked):
        line = _plainly_asked(line)
    return Heard(said, line, corrected, names, explained / weight if weight else 0.0)


def _put_right(said: str, tokens: List[str], fixes: List[Tuple[int, int, str]]) -> str:
    """[said] with only [fixes] made to it.

    Made inside the sentence as it was written wherever that is possible, so
    punctuation that separates two questions and the capitals of a new
    customer's name are still there for whoever reads it next.
    """
    spots = list(re.finditer(r"[^\W_]+", said))
    if [m.group(0).lower() for m in spots] != tokens:
        # Numbers or script changed, so there is no original to edit.
        as_said = {m.group(0).lower(): m.group(0) for m in spots}
        out, at = [], 0
        for start, end, right in fixes:
            out += [as_said.get(t, t) for t in tokens[at:start]] + [right]
            at = end
        return " ".join(out + [as_said.get(t, t) for t in tokens[at:]])
    line, at = "", 0
    for start, end, right in fixes:
        line += said[at : spots[start].start()] + right
        at = spots[end - 1].end()
    return line + said[at:]
