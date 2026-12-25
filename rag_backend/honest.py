"""What a model may say to a shopkeeper: no figure it was not given, and no claim to have done something.

Its words are looked at sentence by sentence, before anybody sees them. It once made up
a month's profit, and said twice that it had done something it had not.
"""

from __future__ import annotations

import re
from typing import AsyncIterator, Iterable, Set

import hearing
from spoken_numbers import spoken_numbers

_DID = (r"order(?:ed)?|add(?:ed)?|changed?|updated?|placed?|sent|removed?|set|made|created?|reminded|noted?|saved?|recorded|turned (?:on|off)|switched (?:on|off)|"
        r"enabled|disabled|deleted|cancelled|moved")
# On a line in plain letters, without points and apostrophes: "I've ordered" is "i ve ordered".
_CLAIM = re.compile(
    rf"\b(?:i|we)(?: ve| have| had)?(?: already| just| now)? (?:{_DID})\b(?<!order)(?<!add)(?<!change)(?<!update)(?<!place)(?<!remove)(?<!create)(?<!note)(?<!save)(?<!set)"
    rf"|\b(?:i|we) (?:ve|have) (?:already |just |now )?(?:{_DID})\b"
    r"|\b(?:has|have) (?:now |already |just )?been (?:placed|ordered|updated|added|changed|sent|created|noted|saved|recorded|removed|set|made|turned|switched|enabled|disabled|deleted|cancelled|moved)\b"
    r"|\b(?:maine|mainne|main ne|mene|humne|hamne)\b.*\b(?:diya|di|diye|liya|li|liye|chuka|chuki)\b"
    r"|\b(?:kar|laga|mangwa|manga|bhej|badal|likh|jod|bana|hata|daal|dal|ghata|badha|nikal|nikaal) (?:diya|di|diye|liya|li|liye)(?: hai| hain| gaya| gayi|$)"
    r"|^ho (?:gaya|gayi|gaye)\b|\b(?:order|add|update|save|set|change|cancel|kaam|note|record) ho (?:gaya|gayi|gaye)\b|^done\b|\bdone$"
)
# "The order is placed" says so as well, unless it is about how things go: "is saved when you tap".
_IS_DONE = re.compile(r"\b(?:is|are|was|were) (?:now |already |just )?(?:placed|updated|changed|sent|created|noted|saved|recorded|removed|deleted|cancelled)\b")
_IN_GENERAL = re.compile(r"\b(?:when|whenever|if|once|until|till|after|every|each|by itself|automatically|as soon)\b")
_QUOTED = re.compile(r"[\"“][^\"“”]*[\"”]")
_END = re.compile(r"(?<=[.!?।])\s+")


def numbers(text: str) -> Set[float]:
    """Every number in [text]: "₹1,200", "5 hazaar", "twenty thousand". Small ones in words
    are left out: "ek baar" and "do din" are not figures."""
    digits = re.sub(r"(?<=\d),(?=\d)", "", text)
    found = {float(n) for n in re.findall(r"\d+(?:\.\d+)?", digits)}
    return found | {n for n in spoken_numbers(hearing.latin(text)) if n >= 10}


def claims(sentence: str) -> bool:
    """Whether [sentence] says that something was done. Nothing was."""
    plain = hearing.plain(sentence)
    return bool(_CLAIM.search(plain) or _IS_DONE.search(plain) and not _IN_GENERAL.search(plain))


def sound(sentence: str, known: Set[float]) -> bool:
    """Whether [sentence] holds only figures it was given, and claims nothing."""
    if claims(sentence):
        return False
    return all(n in known or any(abs(n - k) < 0.5 and n == round(k) for k in known) for n in numbers(sentence))


async def sentences(words: AsyncIterator[str], known: Iterable[float], examples: bool = False) -> AsyncIterator[str]:
    """The sound sentences of [words], each as soon as it is whole.

    With [examples], what stands in quotation marks is something to say to her ("20 Maggi
    aa gaye"), and says nothing itself."""
    given, waiting = set(known), ""

    def fine(sentence: str) -> bool:
        return bool(sentence.strip()) and sound(_QUOTED.sub(" ", sentence) if examples else sentence, given)

    async for piece in words:
        waiting += piece
        *whole, waiting = _END.split(waiting)
        for sentence in whole:
            if fine(sentence):
                yield sentence.strip()
    if fine(waiting):
        yield waiting.strip()
