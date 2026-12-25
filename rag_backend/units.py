"""Packs: "2 boxes" of a ten-to-a-box product is 20 pieces.

The app stores every quantity in a product's base unit. A product can also
have a pack — "1 box = 10 pcs", set on the product or by a rule in Settings ›
Unit conversions — and people count in packs. Everything the assistant writes
has to be in base units, so a number said in packs is multiplied here, once,
before anything is previewed or written.

The rules mirror the app's `resolveUnitConversion`
(`lib/services/unit_conversion_planner.dart`); the two have to agree, or a
product the assistant creates would follow a different conversion from the
one Settings shows.
"""

from __future__ import annotations

import re
from typing import Any, Dict, Iterable, List, Optional, Tuple

def same_label(a: Any, b: Any) -> bool:
    """Hand-typed labels — units, brands, sizes — compared as people mean them."""
    return str(a or "").strip().lower() == str(b or "").strip().lower()


def names_unit(word: str, unit: str) -> bool:
    """Whether `word` is `unit` said out loud: "box", "boxes", "Box"."""
    w = str(word or "").strip().lower()
    u = str(unit or "").strip().lower()
    return bool(u) and w in {u, u + "s", u + "es"}


# Weights in grams, and what is poured in millilitres.
_MEASURES = {word: (kind, size) for kind, size, words in (
    ("weight", 1000.0, "kg kgs kilo kilos kilogram kilograms"), ("weight", 1.0, "g gm gms gram grams"), ("weight", 100000.0, "quintal quintals qtl kuntal"), ("weight", 1000000.0, "ton tons tonne tonnes"),
    ("volume", 1000.0, "l lt ltr ltrs litre litres liter liters"), ("volume", 1.0, "ml mls"),
) for word in words.split()}
_SIZE = re.compile(rf"(\d+(?:\.\d+)?)\s*({'|'.join(sorted(_MEASURES, key=len, reverse=True))})\b")


def measure(unit: str) -> Optional[Tuple[str, float]]:
    """("weight", 1000) for "kilo". None for what is counted in pieces."""
    return _MEASURES.get(str(unit or "").strip().lower())


def pieces(amount: float, unit: str, base_unit: str, name: str) -> Optional[float]:
    """How many of a product [amount] [unit] are, or None when that is not known.

    500 gram of what is counted in kilos is half of one, and 10 kg of "Atta 5kg" are two bags."""
    said, own = measure(unit), measure(base_unit)
    if said is None:
        return None
    if own is None:
        sizes = _SIZE.findall(name.lower())
        if not sizes:
            return None
        kind, scale = _MEASURES[sizes[-1][1]]
        own = (kind, scale * float(sizes[-1][0]))
    return round(amount * said[1] / own[1], 6) if own[0] == said[0] and own[1] else None


# Words for the same pack. A patta is a strip; a peti and a carton are what suppliers send.
_SAME = [frozenset(words.split()) for words in (
    "strip strips patta patte patti", "box boxes dabba dabbe", "carton cartons ctn peti petiyan case cases crate crates outer outers",
    "packet packets pkt pack packs paket pouch pouches", "bottle bottles botal shishi", "bag bags bori boriyan sack sacks katta katte", "bundle bundles gaddi",
)]

# One of these is one piece, unless the shop says otherwise.
SINGLES = frozenset(
    "pc pcs piece pieces pis nag nos no number unit units item items cheez packet packets pkt pack packs paket pouch pouches bottle bottles botal shishi jar jars tin tins tube tubes "
    "sachet sachets can cans roll rolls bar bars strip strips patta patte patti card cards tablet tablets tab tabs capsule capsules goli cup cups glass dibba dibbe dibbi dibiya".split()
)
_BAGS = _SAME[5]


def one_is_one(unit: str, name: str) -> bool:
    """Whether one [unit] of a product is one of it: a packet always, a bag of "Cement 50kg" too."""
    if unit in SINGLES:
        return True
    sizes = _SIZE.findall(name.lower())
    return unit in _BAGS and bool(sizes) and _MEASURES[sizes[-1][1]][0] == "weight" and _MEASURES[sizes[-1][1]][1] * float(sizes[-1][0]) >= 5000


def known(word: str) -> bool:
    """Whether [word] is something goods are counted in."""
    return word in SINGLES or word in _MEASURES or any(word in group for group in _SAME) or word in {"tray", "trays", "dozen", "darjan", "set", "sets", "pair", "pairs", "jodi", "ream"}


def same_pack(word: str, unit: str) -> bool:
    """Whether [word] is what the shop calls [unit]: "patte" is strip, "boxes" is box."""
    w, u = str(word or "").strip().lower(), str(unit or "").strip().lower()
    return bool(w and u) and (names_unit(w, u) or names_unit(u, w) or any(w in group and u in group for group in _SAME))


def breakdown(quantity: int, base_unit: str, pack_unit: str, units_per_pack: int) -> str:
    """'5 box 3 pcs' for 53 at ten to a box; the app's formatQuantityWithUnits."""
    quantity = max(0, int(quantity))
    if units_per_pack <= 1 or not pack_unit:
        return f"{quantity} {base_unit}"
    packs, pieces = divmod(quantity, units_per_pack)
    if packs == 0:
        return f"{pieces} {base_unit}"
    if pieces == 0:
        return f"{packs} {pack_unit}"
    return f"{packs} {pack_unit} {pieces} {base_unit}"


# --- Settings › Unit conversions ---------------------------------------------


def rules_from_settings(raw: Any) -> List[Dict[str, Any]]:
    """`settings.unitConversions`, minus anything a save could never produce."""
    rules: List[Dict[str, Any]] = []
    if not isinstance(raw, list):
        return rules
    for entry in raw:
        if not isinstance(entry, dict):
            continue
        try:
            per_pack = int(entry.get("unitsPerPack") or 0)
        except (TypeError, ValueError):
            continue
        pack = str(entry.get("packUnit") or "").strip()
        base = str(entry.get("baseUnit") or "").strip()
        if not entry.get("id") or per_pack < 2 or not pack or not base:
            continue
        if same_label(pack, base):
            continue
        rules.append(entry)
    return rules


def _pinned(rule: Dict[str, Any]) -> Dict[str, bool]:
    return {
        "category": bool(str(rule.get("categoryId") or "")),
        "company": bool(str(rule.get("company") or "").strip()),
        "size": bool(str(rule.get("size") or "").strip()),
    }


def _matches(rule: Dict[str, Any], category_id: str, company: str, size: str) -> bool:
    if rule.get("categoryId") and rule["categoryId"] != category_id:
        return False
    if str(rule.get("company") or "").strip() and not same_label(rule["company"], company):
        return False
    if str(rule.get("size") or "").strip() and not same_label(rule["size"], size):
        return False
    return True


def _rank(rule: Dict[str, Any]) -> tuple:
    pinned = _pinned(rule)
    specificity = sum(pinned.values())
    # Between equally specific rules: sub-category, then brand, then category.
    precedence = 4 * pinned["size"] + 2 * pinned["company"] + pinned["category"]
    return (specificity, precedence)


def resolve_rule(
    rules: Iterable[Dict[str, Any]],
    category_id: str = "",
    company: str = "",
    size: str = "",
) -> Optional[Dict[str, Any]]:
    """The rule a product with these attributes follows, or None.

    The most specific match wins; Settings refuses two rules with the same
    scope, so the ranking always has one answer.
    """
    best: Optional[Dict[str, Any]] = None
    for rule in rules:
        if not _matches(rule, category_id or "", company or "", size or ""):
            continue
        if best is None or _rank(rule) > _rank(best):
            best = rule
    return best


def units_for_new_product(
    rules: Iterable[Dict[str, Any]],
    unit: str,
    category_id: str = "",
    company: str = "",
    size: str = "",
) -> Dict[str, Any]:
    """The unit fields a new product should be created with.

    A new product holds no stock yet, so it takes its rule's units outright —
    unless the person named a unit the rule is not counted in ("kg" under
    "1 box = 10 pcs"), which is theirs to keep.
    """
    base = (unit or "").strip() or "pcs"
    plain = {"unit": base, "baseUnit": base, "packUnit": "box", "unitsPerPack": 1}
    rule = resolve_rule(rules, category_id, company, size)
    if rule is None:
        return plain
    if unit and not same_label(unit, rule["baseUnit"]):
        return plain
    return {
        "unit": rule["baseUnit"],
        "baseUnit": rule["baseUnit"],
        "packUnit": rule["packUnit"],
        "unitsPerPack": int(rule["unitsPerPack"]),
    }
