"""Detect whether a shopkeeper wrote in English or Hinglish.

Nova replies in the language the question arrived in. Detection is deliberately
cheap and local: a handful of Hindi function words written in Latin script is
enough, and a false English call is safer than routing a plain English lookup
through a Hinglish template.
"""

from __future__ import annotations

import re
from typing import Optional

# Distinctly Hindi tokens as they are typed on a phone keyboard. English
# inventory words (`stock`, `order`) are omitted on purpose — they appear in
# both languages and would paint every lookup as Hinglish.
_MARKERS = frozenset({
    "kya", "hai", "hain", "ho", "hun", "hoon", "kitna", "kitne", "kitni",
    "dikhao", "dikha", "dikhaiye", "batao", "bata", "bataiye", "karo",
    "karna", "karni", "kijiye", "chahiye", "mera", "meri", "mere", "mujhe",
    "nahi", "nahin", "haan", "han", "theek", "thik", "accha", "acha",
    "kaise", "kaisa", "kaisi", "kahan", "kyun", "kyu", "matlab", "abhi",
    "jaldi", "thoda", "zyada", "jyada", "kam", "bhai", "yaar", "namaste",
    "namaskar", "shukriya", "dhanyavad", "alvida", "samajh", "madad",
    "saman", "maal", "dukaan", "dukan", "bikri", "munafa", "khatam",
    "baki", "baaki", "saara", "apna", "apni", "daalo", "dalo", "badhao",
    "ghatao", "nikalo", "chahiye", "wala", "wali", "wale", "ji",
})

_WORD = re.compile(r"[a-zA-Z]+")


def tokens(text: str) -> list:
    return [w.lower() for w in _WORD.findall(text or "")]


def detect(question: Optional[str]) -> str:
    """Return ``hinglish`` or ``english``."""
    words = tokens(question or "")
    if not words:
        return "english"
    hits = sum(1 for w in words if w in _MARKERS)
    if hits >= 1:
        return "hinglish"
    return "english"


def is_hinglish(question: Optional[str]) -> bool:
    return detect(question) == "hinglish"
