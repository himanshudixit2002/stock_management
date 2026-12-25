"""Numbers as they are said in a shop: "dhai sau rupaye", "do darjan", "चालीस".

Used wherever something typed or spoken has to be checked against, or read for,
a price or a count.
"""

from __future__ import annotations

import json
import os
import re
from typing import List, NamedTuple, Optional, Set

# Every number from 0 to 99 as it is said and written, in both scripts. The app
# has the same list in spoken_value.dart, and folds spellings the same way; a
# test there keeps the two equal.
_ONE_SPELLING = (
    ("\u093c", ""), ("ँ", "ं"), ("ी", "ि"), ("ू", "ु"), ("ई", "इ"), ("ऊ", "उ"), ("न्", "ं"), ("ट्ठ", "ठ"), ("च्छ", "छ"),
    ("aa", "a"), ("ee", "i"), ("oo", "u"), ("chh", "ch"), ("chch", "ch"),
)


def _same_letters(word: str) -> str:
    """"chaalees" and "chalis", "पच्चीस" and "पचीस" as one spelling."""
    word = word.lower()
    for written, kept in _ONE_SPELLING:
        word = word.replace(written, kept)
    word = re.sub(r"([क-ह])्\1", r"\1", word)
    return re.sub(r"([a-z])\1+", r"\1", word)


def _word_set(words: str) -> Set[str]:
    return {_same_letters(w) for w in words.split()}


with open(os.path.join(os.path.dirname(__file__), "number_words.json"), encoding="utf-8") as _handle:
    _WRITTEN = {int(n): words.split() for n, words in json.load(_handle).items()}
_SMALL = {_same_letters(w): n for n, words in _WRITTEN.items() for w in words}
_HUNDRED = _word_set("hundred sau सौ हंड्रेड")
_THOUSAND = _word_set("thousand hazaar hazar hajar हज़ार हजार थाउजेंड")
_LAKH = _word_set("lakh lakhs lac lacs लाख")
_CRORE = _word_set("crore crores karod करोड़ करोड")
_DOZEN = _word_set("dozen dozens darjan darzan दर्जन दरजन डजन")
_FRACTION = {
    w: value
    for value, words in ((1.5, "dedh ded derh डेढ़ डेढ"), (2.5, "dhai adhai ढाई अढ़ाई"), (1.25, "sava sawa सवा"), (0.5, "half aadha adha आधा हाफ"))
    for w in _word_set(words)
}
_AND_HALF = _word_set("saadhe sadhe sarhe saade sade साढ़े साढे")
_LESS_QUARTER = _word_set("paune pone पौने")


# What a number was counted in says what it can be. "Dhai sau gram" is a pack
# size: neither the price nor the stock, however sure the model sounds.
MONEY = _word_set(
    "rs rupee rupees rupaye rupay rupaya rupiya rupya rupiye rupaiya rupaiye rupiah inr "
    "रुपये रुपए रूपये रुपया रुपय रु रूपए रुपैया"
)
PACK_SIZE = _word_set("g gm gms gram grams ml mili inch ग्राम एमएल मिली इंच")
COUNTED = _word_set(
    "pc pcs piece pieces pis nos nag unit units packet packets paket pack packs pouch pouches bottle bottles botal box "
    "boxes dabba dabbe peti petiyan carton cartons case cases strip strips patta patte tube tubes jar jars tin tins vial "
    "vials bag bags bundle bundles bori katta kg kgs kilo litre liter पीस पैकेट पाकेट पैक पाउच बोतल नग डिब्बा डिब्बे पेटी कार्टन बोरी किलो केजी लीटर"
)


def _scale(word: str) -> int:
    return 100 if word in _HUNDRED else 1000 if word in _THOUSAND else 100000 if word in _LAKH else 10000000 if word in _CRORE else 12 if word in _DOZEN else 0


def _small(word: str) -> Optional[float]:
    if re.fullmatch(r"\d+(\.\d+)?", word):
        return float(word)
    return _SMALL.get(word)


# "do" is two, unless it is the end of "kar do" or the start of "do you have".
_NOT_TWO_AFTER = _word_set(
    "kar de rehne jaane chhod chhor rakh likh daal dal bata hata bana laga jod nikaal nikal bhej bech mangwa manga badha ghata dikha khol chadha utha "
    "i you we they to can could please how "
    "कर दे रहने जाने छोड़ छोड रख लिख डाल बता हटा बना लगा जोड़ निकाल भेज बेच मंगवा मंगा बढ़ा घटा दिखा खोल चढ़ा उठा"
)
_NOT_TWO_BEFORE = _word_set("na naa ना not you i we it this that have know")


def _number_at(words: List[str], at: int) -> Optional[float]:
    word = words[at] if at < len(words) else ""
    if word in ("do", "दो") and (
        at and words[at - 1] in _NOT_TWO_AFTER or at + 1 < len(words) and words[at + 1] in _NOT_TWO_BEFORE
    ):
        return None
    return _small(word)


class Number(NamedTuple):
    value: float
    start: int      # first word of it, and the word after its last
    end: int
    lead: str       # the word before it, unless that one belongs to the number before
    after: str
    dozens: bool


def words_of(said: str) -> List[str]:
    """[said] as words in one spelling, digits of any Indian script as 0-9."""
    text = "".join(str(int(ch)) if ch.isdigit() else ch for ch in said).replace("₹", " rs ").replace("/-", " rs ")
    text = re.sub(r"(?<=\d),(?=\d)", "", text)
    text = re.sub(r"(?<=\d)[kK]\b", " hazaar", text)              # "5k", as it is typed
    return [_same_letters(w) for w in re.findall(r"\d+(?:\.\d+)?|[^\W\d_]+(?:[\u0900-\u0D7F]+[^\W\d_]*)*", text)]


def spoken_numbers(said: str) -> Set[float]:
    """The numbers spoken in [said], each worked out whole: "ek sau chalis" is
    140, and neither 100 nor 40."""
    return {n.value for n in numbers_in(words_of(said))}


def said_as(said: str, money: bool) -> Set[float]:
    """The numbers in [said] that can be a price ([money]) or a count."""
    wrong = PACK_SIZE | (COUNTED if money else MONEY)
    return {
        n.value for n in numbers_in(words_of(said))
        if n.after not in wrong and not (money and n.dozens) and not (n.lead in MONEY and not money)
    }


def numbers_in(words: List[str]) -> List[Number]:
    """Each number in [words], with what stands on either side of it."""
    found: List[Number] = []
    taken = 0  # words up to here are spoken for

    def keep(value: float, start: int, end: int) -> None:
        nonlocal taken
        # The rupees in "das rupaye, do darjan" belong to the ten.
        lead = words[start - 1] if start > taken else ""
        after = words[end] if end < len(words) else ""
        taken = end + 1 if after in MONEY | COUNTED | PACK_SIZE else end
        found.append(Number(round(value, 2), start, end, lead, after, words[end - 1] in _DOZEN))

    i = 0
    while i < len(words):
        word, after = words[i], words[i + 1] if i + 1 < len(words) else ""
        # "Saadhe teen sau" is 350, "paune do sau" 175, "sava do hazaar" 2,250.
        extra = 0.5 if word in _AND_HALF else -0.25 if word in _LESS_QUARTER else 0.25 if _FRACTION.get(word) == 1.25 else 0
        if extra:
            base = _number_at(words, i + 1)
            if base is not None:
                scale = _scale(words[i + 2]) if i + 2 < len(words) else 0
                end = i + (3 if scale else 2)
                keep((base + extra) * (scale or 1), i, end)
                i = end
                continue
            if word in _LESS_QUARTER and _scale(after):
                keep(0.75 * _scale(after), i, i + 2)              # "paune sau" is 75
                i += 2
                continue
        if word in _FRACTION:
            if _scale(after):
                keep(_FRACTION[word] * _scale(after), i, i + 2)
                i += 2
                continue
            keep(_FRACTION[word], i, i + 1)
            i += 1
            continue
        total, current, start, last = 0.0, None, i, 0
        while i < len(words):
            n, scale = _number_at(words, i), _scale(words[i])
            if n is not None:
                if current is None:
                    current = float(n)
                elif current and current % 100 == 0 and n < 100:
                    current += n
                elif 20 <= current < 100 and current % 10 == 0 and n < 10:
                    current += n
                else:
                    break
            elif scale == 100 and (current or 0) < 100:
                current = (current or 1) * 100
            elif scale >= 1000 and (not last or scale < last):
                # "Ek lakh bees hazaar": each word for thousands is smaller than the one before.
                total, current, last = total + (current or 1) * scale, None, scale
            elif scale == 12:
                current = (current or 1) * 12
                i += 1
                break
            else:
                break
            i += 1
        if i == start:
            i += 1
        else:
            keep(total + (current or 0), start, i)
    return found


# ---------------------------------------------------------------------------
# The other way round: a number as she says it
# ---------------------------------------------------------------------------

_BIG = ((10_000_000, "करोड़", "crore"), (100_000, "लाख", "lakh"), (1000, "हज़ार", "thousand"), (100, "सौ", "hundred"))


def _two_digits(n: int, hindi: bool) -> str:
    if hindi:
        return next(w for w in _WRITTEN[n] if "\u0900" <= w[0] <= "\u097f")
    if n <= 20 or n % 10 == 0:
        return _WRITTEN[n][0]
    return f"{_WRITTEN[n - n % 10][0]}-{_WRITTEN[n % 10][0]}"


def in_words(n: int, hindi: bool) -> str:
    """[n] in words, counted in lakh and crore: 125000 is "एक लाख पच्चीस हज़ार".

    Given the digits "1,25,000", a voice says "one, twenty-five thousand".
    """
    for size, hi, en in _BIG:
        if n >= size:
            rest = f" {in_words(n % size, hindi)}" if n % size else ""
            return f"{in_words(n // size, hindi)} {hi if hindi else en}{rest}"
    return _two_digits(n, hindi)
