"""What the voice is given to say: sums, sizes and codes written out as people say them.

Google's voice reads words very well and numbers as it likes. A speech recogniser wrote down
what was really heard: "1,25,000" was "one, 25 thousand", "₹12,500" was "12 rupees 500", and
the app's own name "Himachal SK". So whatever can go wrong is written out here first, for
every page of the app alike: large sums in lakh and crore, "2.5 kg" as "ढाई किलो", a phone
number digit by digit.

The line keeps its words. For each one as it stands on the screen there is what is said for
it and how long that takes, which is what lets the words light up as they are heard.
"""

from __future__ import annotations

import re
import unicodedata
from typing import Dict, List, NamedTuple, Optional, Tuple

from spoken_numbers import in_words
from voice_text import _ALSO_ENGLISH, HINDI, in_script


class Word(NamedTuple):
    """One word of the line as it is written, and what is said for it."""

    said: str
    beats: float      # about how many syllables that is
    rest: bool        # a breath may follow


# In a sum the last group has three digits: "28,30,32" is a list of sizes.
_NUMBER = r"\d{1,3}(?:,\d{2,3})*,\d{3}(?:\.\d+)?|\d+(?:\.\d+)?"
_SIGN = r"(?:₹|[Rr]s\.?|INR|रु\.?|रू\.?)"
_MINUS = "([-−–]?)"
_OPENS, _CLOSES = "\"'“”‘’([{*_", "\"'“”‘’)]}*_.,?!।:;…"
_MONEY = re.compile(rf"^{_MINUS}\s?{_SIGN}\s?{_MINUS}({_NUMBER})(k|K|L|[Ll]akhs?|[Ll]acs?|[Cc]r|[Cc]rores?)?(?:/-)?(\+)?(?:/([^\W\d_]\S*))?$")
_MONEY_RANGE = re.compile(rf"^{_SIGN}\s?({_NUMBER})[-–](?:{_SIGN})?\s?({_NUMBER})(?:/-)?$")
_JUST_NUMBER = re.compile(rf"^{_MINUS}({_NUMBER})(\+)?$")
_WITH_UNIT = re.compile(rf"^{_MINUS}({_NUMBER})([A-Za-z]{{1,6}})$")
_PERCENT = re.compile(rf"^{_MINUS}({_NUMBER})%$")
_RANGE = re.compile(r"^(\d{1,4}|\d{1,3}(?:,\d{2,3})*,\d{3})[-–](\d{1,4}|\d{1,3}(?:,\d{2,3})*,\d{3})$")
_LIST = re.compile(r"^\d{1,4}(?:,\d{1,4})+$")
_DATE = re.compile(r"^(\d{1,2})[/-](\d{1,2})[/-](\d{4})$")
_CODE = re.compile(r"^([A-Z]{1,5})[-/_]?0*(\d{1,7})$")
_PHONE = re.compile(r"^(?:\+?91[- ]?)?([6-9]\d{4})[- ]?(\d{5})$")
_FRACTIONS = {"1/2": "0.5", "1/4": "0.25", "3/4": "0.75"}
_RUPEES = {"₹", "Rs", "rs", "INR", "रु", "रू"}
_RUPEE_WORDS = {"रुपये", "रुपए", "रूपये", "रुपया", "rupee", "rupees", "rupaye", "rs"}
# Codes that are spelled out. "LUX-4" is a soap.
_SPELLED = {"INV", "PO", "SO", "PI", "SKU", "EST", "ID", "AC"}

# (written, in Hindi, one in English, several in English). A single letter only counts when small, for
# "3M" is a company and "5G" a SIM; litre and watt are written with a capital.
_UNITS: Dict[str, Tuple[str, str, str]] = {
    written: said
    for names, said in (
        ("kg kgs kilo kilos", ("किलो", "kilo", "kilos")), ("g gm gms gram grams", ("ग्राम", "gram", "grams")), ("ml", ("एमएल", "ml", "ml")),
        ("l L ltr ltrs litre litres liter", ("लीटर", "litre", "litres")), ("m mtr mtrs metre metres", ("मीटर", "metre", "metres")),
        ("cm", ("सेंटीमीटर", "centimetre", "centimetres")), ("ft", ("फुट", "foot", "feet")), ("pcs pc nos piece pieces", ("पीस", "piece", "pieces")),
        ("pkt pkts packet packets", ("पैकेट", "packet", "packets")), ("W", ("वाट", "watt", "watts")), ("doz dz dozen", ("दर्जन", "dozen", "dozen")),
    )
    for written in names.split()
}
# What a price can be for, besides these.
_TIMES = {"day": ("दिन", "day"), "week": ("हफ़्ता", "week"), "month": ("महीना", "month"), "year": ("साल", "year"), "yr": ("साल", "year")}
_SCALES: Dict[str, Tuple[str, str]] = {
    written: said
    for names, said in (
        ("k thousand hazaar hazar हज़ार हजार", ("हज़ार", "thousand")), ("l lakh lakhs lac lacs लाख", ("लाख", "lakh")),
        ("cr crore crores karod करोड़ करोड", ("करोड़", "crore")), ("million मिलियन", ("मिलियन", "million")), ("सौ hundred", ("सौ", "hundred")),
    )
    for written in names.split()
}
# What a thousandth of it is called: "2.35 kg" is "2 किलो 350 ग्राम".
_THOUSANDTH = {"किलो": "g", "लीटर": "ml"}
_LETTERS = dict(zip(
    "ABCDEFGHIJKLMNOPQRSTUVWXYZ",
    "ए बी सी डी ई एफ़ जी एच आई जे के एल एम एन ओ पी क्यू आर एस टी यू वी डब्ल्यू एक्स वाय ज़ेड".split(), strict=True,
))
_MONTHS = (
    "जनवरी फ़रवरी मार्च अप्रैल मई जून जुलाई अगस्त सितंबर अक्टूबर नवंबर दिसंबर".split(),
    "January February March April May June July August September October November December".split(),
)
# Names and words the voice gets wrong, by their small letters: (Hindi, English).
_NAMES = {
    "smartshelfkart": ("स्मार्ट शेल्फ़ कार्ट", "Smart Shelf Kart"), "smartshelf": ("स्मार्ट शेल्फ़", "Smart Shelf"), "nova": ("नोवा", "Nova"),
    # In Hindi letters: "OK." alone came back from the Hindi voice as silence.
    "ok": ("ओके", "Okay"), "okay": ("ओके", "Okay"), "gstin": ("जी एस टी आई एन", "G S T I N"),
}
# Hindi words that are English ones, too, or a name on a shelf: "Main switch", "Banana". On their own they make no line Hindi.
_NO_PROOF = _ALSO_ENGLISH | set("aa ban banana band bas beech bees chai clear de di gin goli hum jab jo late len logo manga mast mat mere mil mile ne petrol practice rok sahib sun tab teen update us use ya".split())
_SIGNS = {"/": ("", ""), "Rs": ("रुपये", "rupees"), "रु": ("रुपये", "rupees"), "→": ("से", "to"), "&": ("और", "and"), "+": ("प्लस", "plus"), "=": ("यानी", "is"), "×": ("गुणा", "times"), "%": ("परसेंट", "percent"), "₹": ("रुपये", "rupees")}


def words(text: str, lang: str) -> List[Word]:
    """[text], word by word as it is written, with what is said for each."""
    hindi = lang.startswith("hi")
    parts = [_edges(token) for token in _tokens(text or "", hindi)]
    out: List[Word] = []
    taken = 0
    for at, (core, tail) in enumerate(parts):
        if core in _RUPEES:
            tail = ""                                # the point of "Rs. 500" ends nothing
        said = ""
        if taken:
            taken -= 1
        else:
            said, taken = _say(core, *_after(parts, at, tail), hindi)
        mark = next((ch for ch in tail if ch in ".,?!।:;…"), "")
        out.append(Word(said + mark, _beats(said, hindi), bool(mark)))
    return out


def joined(line: List[Word]) -> str:
    """The whole line, as the voice is given it."""
    return re.sub(r"\s+([.,?!।:;…])", r"\1", " ".join(w.said for w in line if w.said)).strip()


def _tokens(text: str, hindi: bool) -> List[str]:
    """The words of [text], as many as there are on the screen."""
    tokens = [_plain(word).strip() for word in text.split()]
    line = "\n".join(tokens)
    # What the app says by itself in Hindi comes in English letters, as it stands on the screen. In a line in
    # Hindi letters, and in one that is not Hindi for sure, the English ones are a name from the shop.
    if hindi and not re.search("[\u0900-\u097f]", line) and any(w in HINDI and w not in _NO_PROOF for w in re.findall("[a-z]+", line.lower())):
        return in_script(line).split("\n")
    return tokens


def _plain(text: str) -> str:
    """Without pictures and marks nobody can say."""
    return "".join(" " if unicodedata.category(ch) in {"So", "Sk", "Cs", "Co", "Cn"} or ch in "#|~`•*" else ch for ch in text)


def _edges(token: str) -> Tuple[str, str]:
    """[token] without what stands around it, and what stood behind it."""
    inside = token.lstrip(_OPENS)
    core = inside.rstrip(_CLOSES)
    return core, inside[len(core) :]


def _after(parts: List[Tuple[str, str]], at: int, tail: str) -> Tuple[str, str]:
    """The two words that follow. What belongs to an amount follows it at once, not after a comma."""
    one, mark = parts[at + 1] if at + 1 < len(parts) and not tail else ("", "end")
    return one, parts[at + 2][0] if at + 2 < len(parts) and not mark else ""


def _say(core: str, one: str, two: str, hindi: bool) -> Tuple[str, int]:
    """What is said for [core], and how many of the words after it, [one] and [two], that takes in."""
    if core in _RUPEES and (sum_ := _money_in(f"₹{one}", two, hindi)):
        return sum_[0], 1 + sum_[1]
    if known := _NAMES.get(core.lower()) or _SIGNS.get(core):
        return known[0 if hindi else 1], 0
    # "1,250/-" is money without its sign.
    if sum_ := _money_in(core, one, hindi) or (_money_in(f"₹{core}", "", hindi) if core.endswith("/-") else None):
        return sum_
    if m := _PHONE.match(core) or _PHONE.match(f"{core} {one}"):
        return f"{' '.join(m[1])}, {' '.join(m[2])}", 0 if _PHONE.match(core) else 1
    if (unit := _unit(one)) and core in _FRACTIONS:
        return _measure(_FRACTIONS[core], unit, hindi), 1
    if m := _JUST_NUMBER.match(core):
        if one.lower() in _RUPEE_WORDS:
            return _money(m[1], m[2], hindi), 1
        if len(one) > 1 and one != "Cr" and (scale := _SCALES.get(one.lower())):
            more = two.lower() in _RUPEE_WORDS
            return f"{_minus(m[1], hindi)}{_parts(m[2], hindi)} {_in(scale, hindi)}{f' {_rupees(2, hindi)}' if more else ''}", 1 + more
        # "Maggi 2-Minute Noodles 5 Star": a unit is one only right after its number.
        if unit:
            return _minus(m[1], hindi) + _measure(m[2], unit, hindi), 1
        return _minus(m[1], hindi) + _count(m[2], hindi) + _plus(m[3], hindi), 0
    if m := _PERCENT.match(core):
        return _minus(m[1], hindi) + _parts(m[2], hindi) + (" परसेंट" if hindi else " percent"), 0
    if (m := _WITH_UNIT.match(core)) and (unit := _unit(m[3])):
        return _minus(m[1], hindi) + _measure(m[2], unit, hindi), 0
    if (m := _DATE.match(core)) and 1 <= int(m[2]) <= 12:
        return f"{int(m[1])} {_MONTHS[0 if hindi else 1][int(m[2]) - 1]} {in_words(int(m[3]), hindi)}", 0
    if m := _RANGE.match(core):
        return f"{_count(m[1], hindi)} {_to(hindi)} {_count(m[2], hindi)}", 0
    if _LIST.match(core):
        return core.replace(",", ", "), 0
    if m := _CODE.match(core):
        spelled = m[1] in _SPELLED or not re.search("[AEIOU]", m[1])
        return f"{' '.join(_LETTERS[ch] if hindi else ch for ch in m[1]) if spelled else m[1]} {_count(m[2], hindi)}", 0
    return core, 0


def _in(said: Tuple[str, ...], hindi: bool) -> str:
    return said[0 if hindi else 1]


def _to(hindi: bool) -> str:
    return "से" if hindi else "to"


def _minus(sign: str, hindi: bool) -> str:
    return ("माइनस " if hindi else "minus ") if sign else ""


def _plus(sign: Optional[str], hindi: bool) -> str:
    return (" प्लस" if hindi else " plus") if sign else ""


def _unit(written: str) -> Optional[Tuple[str, str, str]]:
    return _UNITS.get(written) or (_UNITS.get(written.lower()) if len(written) > 1 else None)


def _value(written: str) -> Tuple[int, str]:
    """"1,250.50" as 1250 and "50"."""
    whole, _, small = written.replace(",", "").partition(".")
    return int(whole), small.rstrip("0")


def _whole(n: int, hindi: bool) -> str:
    """Small numbers she reads right by herself. Nobody has a word for the very large ones."""
    return str(n) if n < 1000 else in_words(n, hindi) if n < 10**12 else " ".join(str(n))


def _count(written: str, hindi: bool) -> str:
    whole, small = _value(written)
    if "," not in written and len(written.partition(".")[0]) >= 7:
        # A code on a packet, not an amount.
        return ", ".join(" ".join(written[at : at + 4]) for at in range(0, len(written), 4))
    return f"{_whole(whole, hindi)} {'पॉइंट' if hindi else 'point'} {' '.join(small)}" if small else _whole(whole, hindi)


def _money_in(written: str, after: str, hindi: bool) -> Optional[Tuple[str, int]]:
    """The sum that [written] is, sign and all. [after] is a part of it in "₹5 lakh"."""
    if m := _MONEY_RANGE.match(written):
        return f"{_count(m[1], hindi)} {_to(hindi)} {_money('', m[2], hindi)}", 0
    if not (m := _MONEY.match(written)):
        return None
    scale = _SCALES.get((m[4] or after).lower())
    if scale:
        sum_ = f"{_minus(m[1] or m[2], hindi)}{_parts(m[3], hindi)} {_in(scale, hindi)} {_rupees(2, hindi)}"
    else:
        sum_ = _money(m[1] or m[2], m[3], hindi)
    return sum_ + _plus(m[5], hindi) + (_per(m[6], hindi) if m[6] else ""), int(bool(scale) and not m[4])


def _per(what: str, hindi: bool) -> str:
    """The "a kilo" of "₹40/kg"."""
    if unit := _unit(what) or _TIMES.get(what.lower()):
        return f" {unit[0]}" if hindi else f" a {unit[1]}"
    return f" {'प्रति' if hindi else 'per'} {what}"


def _money(sign: str, written: str, hindi: bool) -> str:
    whole, small = _value(written)
    paise = int((small + "00")[:2])
    some = [f"{_whole(whole, hindi)} {_rupees(whole, hindi)}"] if whole or not paise else []
    if paise:
        some.append(f"{paise} {'पैसे' if hindi else 'paise'}")
    return _minus(sign, hindi) + " ".join(some)


def _rupees(n: int, hindi: bool) -> str:
    return ("रुपया" if n == 1 else "रुपये") if hindi else ("rupee" if n == 1 else "rupees")


# "डेढ़", "ढाई" and "साढ़े" are what a shop says. "दो दशमलव पाँच" is what a school says.
_HALVES = {0: "आधा", 1: "डेढ़", 2: "ढाई"}


def _quarters(whole: int, small: str, hindi: bool) -> Optional[str]:
    n = _whole(whole, hindi)
    if hindi:
        # Not from a hundred on: "साढ़े तीन हज़ार" is 3,500, and not 3,000 and a half.
        return None if whole >= 100 else {
            "5": _HALVES.get(whole, f"साढ़े {n}"), "25": {0: "पाव", 1: "सवा"}.get(whole, f"सवा {n}"),
            "75": "पौन" if whole == 0 else f"पौने {_whole(whole + 1, hindi)}",
        }.get(small)
    return {"5": f"{n} and a half", "25": f"{n} and a quarter", "75": f"{n} and three quarters"}.get(small) if whole else None


def _parts(written: str, hindi: bool) -> str:
    whole, small = _value(written)
    return (small and _quarters(whole, small, hindi)) or _count(written, hindi)


def _measure(written: str, unit: Tuple[str, str, str], hindi: bool) -> str:
    whole, small = _value(written)
    name = unit[0] if hindi else unit[1 if whole == 1 and not small else 2]
    if not small:
        return f"{_whole(whole, hindi)} {name}"
    if not hindi and whole == 0 and small == "5":
        return f"half a {unit[1]}"
    if said := _quarters(whole, small, hindi):
        return f"{said} {name}"
    if finer := _THOUSANDTH.get(unit[0]):
        rest = f"{int((small + '000')[:3])} {_UNITS[finer][0 if hindi else 2]}"
        return f"{_whole(whole, hindi)} {unit[0] if hindi else unit[1 if whole == 1 else 2]} {rest}" if whole else rest
    return f"{_count(written, hindi)} {name}"


# ---------------------------------------------------------------------------
# How long a word takes
# ---------------------------------------------------------------------------


_CONSONANT = "[\\u0915-\\u0939\\u0958-\\u095f]\\u093c?"


def _beats(said: str, hindi: bool) -> float:
    """About how many syllables [said] has."""
    return float(sum(_syllables(w, hindi) for w in re.findall(r"\d+|[A-Za-z']+|[\u0900-\u097F]+", said)))


def _syllables(word: str, hindi: bool) -> int:
    if word.isdigit():
        return sum(_syllables(w, hindi) for w in re.split(r"[\s-]", in_words(int(word), hindi))) if len(word) < 10 else 2 * len(word)
    if "\u0900" <= word[0] <= "\u097f":
        # Every letter is one, unless it is joined to the next; the last one is mostly not heard.
        full = re.findall(rf"{_CONSONANT}(?!\u094d)|[\u0904-\u0914]", word)
        silent = len(full) > 1 and re.search(rf"{_CONSONANT}$", word) is not None
        return max(1, len(full) - silent)
    if word.isupper() and len(word) < 5:
        return len(word)
    return max(1, len(re.findall(r"[aeiouy]+", re.sub(r"e$", "", word.lower()))))


class Reader:
    """Tells which words are in each piece of a line's sound, and when each of them ends.

    Google does not say. But she takes her breaths after commas and full stops, and a word
    takes about as long as it has syllables, which is near enough for the eye.
    """

    # Seconds for a syllable at the pace she speaks (voice_cloud.PACE), the middle of 13 real lines. With
    # these, a speech recogniser heard in each of their 29 pieces just the words this class put there.
    _SYLLABLE = {"hi": 0.158, "en": 0.181}

    def __init__(self, line: List[Word], lang: str) -> None:
        self._line = line
        self._at = 0
        self._syllable = self._SYLLABLE.get(lang[:2], 0.17)

    def read(self, heard: List[bool], last: bool) -> List[int]:
        """The milliseconds into this piece at which its words end. [heard] says for every
        20 ms of it whether she speaks."""
        spoken = [n for n, speaks in enumerate(heard) if speaks]
        end = len(self._line) if last else self._until(len(spoken) * 0.02)
        words = self._line[self._at : end]
        self._at = end
        whole, said, out = sum(w.beats for w in words), 0.0, []
        for word in words:
            said += word.beats
            share = said / whole if whole else 1.0
            step = spoken[min(len(spoken) - 1, max(0, round(share * len(spoken)) - 1))] if spoken else 0
            out.append((step + 1) * 20)
        return out

    def _until(self, seconds: float) -> int:
        """The word this piece ends with: about as many as fit, and best one with a breath after it."""
        best, least, beats = self._at, float("inf"), 0.0
        for n in range(self._at, len(self._line)):
            beats += self._line[n].beats
            off = abs(beats - seconds / self._syllable) + (0 if self._line[n].rest else 2.5)
            if off < least:
                best, least = n + 1, off
        if (said := sum(w.beats for w in self._line[self._at : best])) and self._line[best - 1].rest:
            # Now it is known how fast she really is today.
            self._syllable = (self._syllable + seconds / said) / 2
        return best
