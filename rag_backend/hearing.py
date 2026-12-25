"""How words sound, whoever spells them.

"Maggi" arrives as *maigi*, *meggie* or मैगी, "Parle-G" as *parlay ji*. Speech is
not spelled, and neither is typing on a phone. This turns Hindi script into Latin
letters and says how alike two words sound in an Indian accent. ``names.py`` uses
it to find what a shop sells; a model works out the rest of the sentence.
"""

from __future__ import annotations

import re
import unicodedata
from functools import lru_cache
from typing import Dict, List, Tuple

from rapidfuzz.distance import Indel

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
        elif ch == "ए" and parts and parts[-1][0][-1] in "ai":
            # As people type it: gaye, aaye, diye, chahiye.
            parts.append(("ye", True, False))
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
        "kaam": "काम", "hundred": "हंड्रेड", "thousand": "थाउजेंड थाउजंड", "dozen": "डजन", "half": "हाफ",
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
        (r"aa+", "a"), (r"tch", "ch"), (r"ck", "k"), (r"dge", "j"), (r"ph", "f"), (r"sch", "sk"), (r"tion", "shan"),
        (r"x", "ks"), (r"qu?", "k"), (r"w", "v"), (r"z", "j"),
        (r"c(?=[eiy])", "s"), (r"c(?!h)", "k"), (r"g(?=[eiy])", "j"),
        # Breath and place that Indian languages split and recognisers merge.
        (r"chh", "ch"), (r"(?<=[bdgjkpt])h", ""), (r"sh", "s"), (r"(?<=[aeiou])h(?![aeiou])", ""),
        (r"(?:ee|ea|ie|ey|y$|y(?![aeiou]))", "i"), (r"(?:oo|ou|ue|ew)", "u"), (r"(?:ai|ay|ei)", "e"),
        (r"(?:au|aw|oa|ow)", "o"),
        (r"(.)\1+", r"\1"),
        # A final e is silent in English ("rate") and light in Hindi ("kure").
        (r"(?<=[^aeiou])e$", ""),
    )
)
_COMPILED = [(re.compile(p), r) for p, r in _FOLDS]
_SOFT_G = re.compile(r"g(?=[eiy])")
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
def _sounds(word: str) -> Tuple[str, ...]:
    """With a g before e or i both ways: soft in "ginger", hard in "maigi" and "colget"."""
    soft = sound(word)
    return (soft, sound(_SOFT_G.sub("gh", word))) if _SOFT_G.search(word) else (soft,)


@lru_cache(maxsize=20000)
def _bones(heard: str) -> str:
    """The consonants, which survive an accent far better than the vowels."""
    lead = heard[:1] if heard[:1] in "aeiou" else ""
    return ("a" if lead else "") + _VOWEL.sub("", heard)


# How near two vowels are: "maigi" is maggi and "sarf" is surf, but "cheeni" is never chana.
_NEAR = {frozenset(pair): near for pair, near in (("ae", 0.6), ("ei", 0.6), ("ou", 0.7), ("ao", 0.5), ("au", 0.6), ("ai", 0.0), ("eo", 0.0), ("eu", 0.0), ("io", 0.0), ("iu", 0.0))}


def _vowels_alike(x: str, y: str) -> float:
    """The same for the vowels of two words with the same consonants."""
    a, b = "".join(v[0] for v in _VOWEL.findall(x)), "".join(v[0] for v in _VOWEL.findall(y))
    if len(a) != len(b):
        return 0.6 + 0.4 * Indel.normalized_similarity(a, b) if a and b else 0.6
    return sum(1.0 if v == w else _NEAR[frozenset((v, w))] for v, w in zip(a, b)) / len(a) if a else 1.0


@lru_cache(maxsize=50000)
def alike(a: str, b: str) -> float:
    """How alike two words sound, from 0 to 1."""
    if a == b:
        return 1.0
    return max(_alike(x, y) for x in _sounds(a) for y in _sounds(b))


def _alike(x: str, y: str) -> float:
    if x == y:
        return 0.99
    p, q = _bones(x), _bones(y)
    whole = Indel.normalized_similarity(x, y)
    bones = Indel.normalized_similarity(p, q)
    score = 0.5 * whole + 0.5 * bones
    if p == q and len(p) > 1:
        a_vowels, b_vowels = _VOWEL.findall(x), _VOWEL.findall(y)
        # Two consonants are not much to go by: "dolo" is no "dal", and "dil" is neither.
        # Three are, or two with as many vowels around them and one of those the same.
        if len(p) > 2 or len(a_vowels) == len(b_vowels) > 0 and (a_vowels[0] == b_vowels[0] or a_vowels[-1] == b_vowels[-1]):
            near = _vowels_alike(x, y)
            # As many vowels, and nearly the same ones, is the same word: "colget". "Frooti"
            # has the consonants of "fruit" and one vowel more, and is something else.
            score = max(score, 0.94) if near >= 0.75 and len(a_vowels) == len(b_vowels) else max(score, 0.86) if near >= 0.5 else min(score, 0.7)
        else:
            score = min(score, 0.7)
    if x[:1] != y[:1] and not (x[:1] in "aeiou" and y[:1] in "aeiou"):
        # People and recognisers alike get the start of a word right.
        score -= 0.12
    return max(0.0, score)


# Letters of the scripts from Arabic to Malayalam, with the signs written on them.
_WORD = re.compile(r"\d+\.\d+|[a-z0-9]+|[\u0600-\u06FF\u0750-\u077F\u0980-\u0D7F]+")
_THOUSANDS = re.compile(r"(?<=\d),(?=\d{2,3}\b)")
_PLAIN = re.compile(r"[\x00-\x7F]*")


def words(text: str) -> List[str]:
    """Lower-case words, without punctuation: "Parle-G 1,000" is parle, g, 1000.

    Hindi comes out in Latin letters; other scripts stay as they are, so that a product
    written in Tamil or Gujarati is still found by its own name.
    """
    text = latin(text or "")
    if not _PLAIN.fullmatch(text):
        # "Nestlé" is nestle, and 20 is 20 in any script.
        text = "".join(str(unicodedata.digit(ch)) if ch.isdigit() else ch for ch in unicodedata.normalize("NFKC", text))
        text = re.sub(r"(?<=[A-Za-z])[\u0300-\u036F]+", "", unicodedata.normalize("NFD", text)) if re.search(r"[\u00C0-\u024F]", text) else text
    return _WORD.findall(_THOUSANDS.sub("", text).lower())


def plain(text: str) -> str:
    return " ".join(words(text))
