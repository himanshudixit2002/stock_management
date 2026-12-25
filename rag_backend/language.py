"""Detect whether a shopkeeper wrote in English or Hinglish.

Nova replies in the language the question arrived in. Detection is deliberately
cheap and local: a handful of Hindi function words written in Latin script is
enough, and a false English call is safer than routing a plain English lookup
through a Hinglish template.
"""

from __future__ import annotations

import contextvars
import re
from typing import Optional

# Distinctly Hindi tokens as they are typed on a phone keyboard. English
# inventory words (`stock`, `order`) are omitted on purpose — they appear in
# both languages and would paint every lookup as Hinglish. The app has the same list
# (nova_voices.dart), for what it says before this server has seen the line.
_MARKERS = frozenset({
    "kya", "hai", "hain", "ho", "hun", "hoon", "kitna", "kitne", "kitni",
    "dikhao", "dikha", "dikhaiye", "batao", "bata", "bataiye", "karo",
    "karna", "karni", "kijiye", "chahiye", "mera", "meri", "mere", "mujhe",
    "nahi", "nahin", "haan", "han", "theek", "thik", "accha", "acha",
    "kaise", "kaisa", "kaisi", "kahan", "kaha", "kidhar", "milegi", "milega", "milenge", "kyun", "kyu", "matlab", "abhi",
    "jaldi", "thoda", "zyada", "jyada", "kam", "bhai", "yaar", "namaste",
    "namaskar", "shukriya", "dhanyavad", "alvida", "samajh", "madad",
    "saman", "maal", "dukaan", "dukan", "bikri", "munafa", "khatam",
    "baki", "baaki", "saara", "apna", "apni", "daalo", "dalo", "badhao",
    "ghatao", "nikalo", "chahiye", "wala", "wali", "wale", "ji",
    "mein", "aur", "ka", "ki", "ko", "kar", "kis", "kaun", "kaunsa", "kab", "daal", "dal", "daalo", "nikal", "nikaal", "nikaalo",
    "mangwa", "mangwao", "mangwana", "manga", "jod", "badha", "chadha", "hata", "ghata", "gaya", "gaye", "gayi", "aaya", "aaye",
    "bik", "bika", "bech", "becha", "doodh", "cheeni", "chini", "namak", "chawal", "makhan", "dahi", "tel", "bacha", "bachi",
    "rehne", "chhodo", "galat", "sahi", "bilkul", "ruko", "arre", "bees", "tees", "pachaas", "chalis", "paanch", "teen",
    "chaar", "saat", "aath", "nau", "sau", "dedh", "dhai", "darjan", "ek", "paisa", "udhaar", "udhar", "kaunsi", "doosra", "pehla",
    "ne", "diya", "diye", "liya", "liye", "lena", "dena", "rakh", "rakho", "mangao", "yaad", "dila", "dilao", "kal", "aaj",
    "parso", "mila", "mili", "tha", "thi", "rupaye", "sabse", "paas", "kharch", "hisaab", "bhejo", "bhej", "kuch", "bhi",
    "phir", "raha", "rahi", "bolo", "sunao", "suno", "zara", "jara",
    "bana", "banao", "badal", "badlo", "khol", "kholo", "likh", "likho", "hatao", "jodo", "laga", "lagao", "kardo", "rahe", "hua", "hui",
    "kise", "kiska", "kiski", "kiske", "kisse", "bache", "samaan", "saamaan", "hisab", "paise", "aap", "aapka", "ke", "kyon", "sab",
})

_WORD = re.compile(r"[a-zA-Z]+")


def tokens(text: str) -> list:
    return [w.lower() for w in _WORD.findall(text or "")]


_SPOKEN: contextvars.ContextVar = contextvars.ContextVar("nova_language", default="")


def use(lang: str) -> None:
    """Settle the language of this turn.

    Decided once, from what was really said. By the time an answer is written
    the question has been tidied into words Nova knows, and "bees maggi daal
    do" no longer looks like Hindi.
    """
    _SPOKEN.set(lang or "")


def detect(question: Optional[str]) -> str:
    """Return ``hinglish`` or ``english``."""
    return _SPOKEN.get() or read(question)


def read(question: Optional[str]) -> str:
    """The language [question] itself is written in, whatever this turn is."""
    if re.search(r"[\u0900-\u097F]", question or ""):
        return "hinglish"
    words = tokens(question or "")
    if not words:
        return "english"
    hits = sum(1 for w in words if w in _MARKERS)
    if hits >= 1:
        return "hinglish"
    return "english"


def is_hinglish(question: Optional[str]) -> bool:
    return detect(question) == "hinglish"
