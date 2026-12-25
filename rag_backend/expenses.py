"""What a shop spends money on: the app's kinds of expense, and the words people use for them."""

from __future__ import annotations

import re
from typing import Tuple

import hearing

# The app's own name for it, what it is called on a card, and how people say it.
KINDS: Tuple[Tuple[str, str, str], ...] = (
    ("rent", "Rent", r"rent|kiraya|lease"),
    ("salaries", "Salary", r"salar\w*|wages?|staff|helper|pagaa?r|tankhwa\w*|cleaner"),
    ("utilities", "Light, water, phone", r"electric\w*|bijli|light|water|paani|internet|wifi|broadband|phone|power|recharge"),
    ("freightOut", "Sending goods", r"freight|transport\w*|delivery|courier|bhada|tempo|cartage"),
    ("marketing", "Marketing", r"ads?|advert\w*|marketing|banners?|pamphlets?|promotion"),
    ("repairs", "Repairs", r"repair\w*|maintenance|servicing|mistri|plumber|electrician"),
    ("professionalFees", "Accountant and other fees", r"accountant|ca|lawyer|legal|consultant|audit"),
    ("travel", "Travel", r"travel|petrol|diesel|fuel|taxi|cab|auto|bus|train|parking|toll"),
    ("insurance", "Insurance", r"insurance|premium"),
    ("bankCharges", "Bank charges", r"bank"),
    ("taxes", "Taxes", r"tax(?:es)?|gst|licen[cs]e"),
)
TITLE = {key: title for key, title, _ in KINDS}
# Kinds a shop makes up for itself, each in the words of both languages.
_ALSO: Tuple[str, ...] = (r"tea|chai|coffee|snacks?|nasht[ae]", r"food|khana|lunch|dinner", r"clean\w*|safai|jhadu", r"stationery|paper|pen|copy", r"packing|packaging|bags?|thel[ie]", r"puja|pooja|festival|diwali")


def kind_of(words: str) -> str:
    """The kind of expense [words] are about, or "other"."""
    said = hearing.plain(words)
    return next((key for key, _, known in KINDS if re.search(rf"\b(?:{known})\b", said)), "other")


def alike(words: str, head: str) -> bool:
    """Whether [words] ask for what is written down as [head]: "tea" for "Chai pani"."""
    said, written = hearing.plain(words), hearing.plain(head)
    kind = kind_of(words)
    return bool(said) and (said in written or kind != "other" and TITLE[kind] == head
                           or any(re.search(rf"\b(?:{known})\b", said) and re.search(rf"\b(?:{known})\b", written) for known in _ALSO))
