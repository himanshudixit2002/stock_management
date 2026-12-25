"""What Nova says aloud, written the way a voice needs it.

The screen shows "Amul Milk ke **6** bache hain". Handed to an English voice,
that comes out as English words nobody has ever said. Hindi voices read Hindi
script, and read the English names in between with the right accent, so the
Hindi half of a sentence is put back into its own script before it is spoken.

Every Hindi word Nova's own lines use has to be in ``hindi_words.txt``; a test reads
the code and fails on one that is not. What the model writes itself is mostly there too:
the file has the few hundred words such sentences are made of.
"""

from __future__ import annotations

import os
import re
from typing import Any, Dict, List, Optional

MAX_SENTENCES = 3
MAX_CHARS = 220

with open(os.path.join(os.path.dirname(__file__), "hindi_words.txt"), encoding="utf-8") as _handle:
    HINDI: Dict[str, str] = dict(line.split(maxsplit=1) for line in _handle.read().splitlines() if line)

# English that Indians say in the middle of Hindi, and that Hindi voices know.
ENGLISH_IN_HINDI = set(
    """
    add order orders stock total rate margin product products offer reminder reminders overdue supplier suppliers customer customers cancel done ready
    clear tap sorry software not a person live good morning afternoon evening bye best sellers shelves shelf set growth reorder point list expire
    expiry packets packet units unit pcs piece pieces whatsapp payment payments bill bills invoice invoices record catalog ok okay superhit star low
    minimum time change limit category categories phone number numbers customer shop report reports whole all nova ai an of the percent cost discount
    rupees yes no print item items first average kg g ml business card entry page pages settings setting video date doctor button try dono scan sale
    sales profit loss cash upi bank online app photo barcode excel staff team role roles user account name address gst tax id help support purchase
    batch batches fresh old new high fast slow week month year today home features menu option options open select save delete edit update google link
    message call sms email password login data internet notification alert alerts figures compare video out choose zero group
    """.split()
)

_NOT_PROSE = re.compile(r"^\s*(?:#{1,6}\s|\||>)")
_BULLET = re.compile(r"^\s*(?:[-*•]|\d+\.)\s+")
_TAGS = re.compile(r"\[(?:STATS|ACTION|PENDING):.*?\]", re.DOTALL)
_MARKS = re.compile(r"[*~`]+|(?<!\w)_|_(?!\w)")
_LINK = re.compile(r"\[([^\]]+)\]\([^)]+\)")
_SENTENCE = re.compile(r"(?<=[.!?।])\s+")
# "₹40/kg" and "₹10-15" are left to voice_words.py: there the rupees come after more than the number.
_RUPEES = re.compile(r"(?<!\d[–-])₹\s?(-?\d+(?:,\d+)*(?:\.\d+)?(?:\s(?:lakhs?|lacs?|crores?|hazaar|thousand)\b)?)(?![\d/+–A-Za-z-]|[,.]\d)")
_WORD = re.compile(r"[A-Za-z]+(?:'[a-z]+)?")


def opening(text: str, sentences: int = MAX_SENTENCES) -> str:
    """The part of an answer worth saying: its first paragraph of prose.

    The app shows this same part in its voice screen (``spokenSummary`` in
    nova_voice_service.dart). The two have to cut in the same place, or what is
    heard is not what is read.
    """
    for paragraph in re.split(r"\n\s*\n", _TAGS.sub("", text or "")):
        lines = [ln for ln in paragraph.split("\n") if ln.strip() and not _NOT_PROSE.match(ln)]
        if not lines:
            continue
        lead: List[str] = []
        for ln in lines:
            if _BULLET.match(ln):
                break
            lead.append(ln)
        chosen = lead or lines[:2]
        said = " ".join(
            ln if re.search(r"[.!?:,;।]$", ln) else f"{ln}."
            for ln in (_MARKS.sub("", _BULLET.sub("", c)).strip() for c in chosen)
        )
        said = re.sub(r"\s+", " ", _LINK.sub(r"\1", said)).strip()
        said = re.sub(r":$", ".", said)
        kept: List[str] = []
        for sentence in _SENTENCE.split(said):
            if len(kept) == sentences or kept and sum(map(len, kept)) + len(sentence) > MAX_CHARS:
                break
            kept.append(sentence)
        return " ".join(kept)
    return ""


def speech(text: str, hinglish: bool, sections: Optional[List[Dict[str, Any]]] = None) -> Optional[Dict[str, str]]:
    """``{text, lang}`` for the voice, or None when there is nothing to say."""
    if sections and len(sections) > 1:
        said = " ".join(filter(None, (opening(str(s.get("text") or ""), 1) for s in sections[:3])))
    else:
        said = opening(text)
    if not said:
        return None
    if not hinglish or not _is_hindi(said):
        return {"text": _english(said), "lang": "en-IN"}
    return {"text": _hindi(said), "lang": "hi-IN"}


# Hindi words that are spelled like English ones.
_ALSO_ENGLISH = {"the", "to", "me", "main", "is", "in", "do", "so", "hi", "are", "se", "par", "log", "din", "sab", "kal", "hue", "ho"}


def _is_hindi(said: str) -> bool:
    """Whether a line is Hindi at all, whoever it is for.

    An English line in the Hindi voice is the worst of both: "at the quantity"
    comes out as "at थे quantity".
    """
    return any(
        w.lower() in HINDI and w.lower() not in _ALSO_ENGLISH
        for w in _WORD.findall(said) if not w[0].isupper() or said.startswith(w)
    )


def _english(said: str) -> str:
    said = _RUPEES.sub(r"\1 rupees", said)
    said = re.sub(r"(\d)\.00\b", r"\1", said)
    said = re.sub(r"\bpcs\b", "pieces", said).replace("→", " to ").replace("%", " percent")
    # "Asha ji", said as one breath rather than two letters.
    return re.sub(r"\s+", " ", re.sub(r"\bji\b", "jee", said)).strip()


def _hindi(said: str) -> str:
    said = _RUPEES.sub(r"\1 रुपये", said)
    said = re.sub(r"(\d)\.00\b", r"\1", said).replace("→", " से ").replace("%", " परसेंट")
    said = in_script(re.sub(r"\bpcs\b", "पीस", said))
    return re.sub(r"\s+", " ", re.sub(r"(?<=[\u0900-\u097F])\.(?=\s|$)", "।", said)).strip()


# People and goods with the name of a Hindi word: "Das ka udhaar" is not what ten owe.
_NAMES_TOO = set("das band banana sun teen bees mast mat goli gin logo manga mil mile late clear petrol".split())
_AFTER_A_NAME = re.compile(r"-|\s+(?:[A-Z]|(?:ka|ke|ki|ko|se|par|pe|ne|mein|aur|ab)\b)")


def in_script(said: str) -> str:
    """The Hindi words of [said] in Hindi letters, word for word. Names and English stay as they are."""

    def script(m: re.Match) -> str:
        word = m.group(0)
        if len(word) > 1 and word.isupper():
            return word                          # "AA Battery"
        # A capital inside a sentence is a name, and names keep their letters.
        start = m.start() == 0 or said[: m.start()].rstrip()[-1:] in ".!?।"
        if word[0].isupper() and (not start or word.lower() in _NAMES_TOO and _AFTER_A_NAME.match(said, m.end())):
            return word
        # "The Power" is a name; "kitne the" is not.
        if word.lower() == "the" and said[m.end() :].lstrip()[:1].isupper():
            return word
        return HINDI.get(word.lower(), word)

    return _WORD.sub(script, said)


def unwritten(text: str) -> List[str]:
    """Latin words left in a Hindi line that are neither names nor English."""
    out = []
    for m in _WORD.finditer(text):
        word = m.group(0)
        if word[0].isupper() or word.lower() in ENGLISH_IN_HINDI or word.lower() in HINDI:
            continue
        out.append(word)
    return out
