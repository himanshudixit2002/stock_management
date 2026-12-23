"""Adding a product by talking to Nova.

"Naya product add karo", "Maggi Masala", "chaudah rupaye, bees packet": each
message is read for whatever it holds, and only what is still missing is asked.

Everything is read from what the person really wrote. The rest of Nova works on
a line already bent towards what the shop sells, which is right for "add 10
maigi" and ruins the name of something new: "Tata Salt" came back as "that
Salt", and "Dettol" as "detail".

Three rules keep the talk short and safe:

* The question that is open is remembered, so "20" answers it.
* Nothing is asked more than twice. After that it is left blank, or put in the
  usual place, and said so on the card.
* Nothing is saved from here. A card is shown, and only a yes saves it.
"""

from __future__ import annotations

import json
import os
import re
from typing import Any, Dict, List, NamedTuple, Optional, Sequence, Tuple

import hearing
import money
import spoken_numbers
from facts import InventoryFacts, ProductFact
from spoken_numbers import COUNTED, MONEY, PACK_SIZE, Number

TOOL = "__new_product__"

NAME, PRICE, COUNT, PLACE, TWIN = "name", "price", "quantity", "location", "twin"


def _words(text: str) -> frozenset:
    return frozenset(w for part in text.split() for w in spoken_numbers.words_of(part))


# ---------------------------------------------------------------------------
# Is this about a new product?
# ---------------------------------------------------------------------------

_THING = r"(?:products?|prodakt|items?|aitam|sku|saa?maa?n|cheez|chij)"
_NEW = r"(?:new|naya|nayi|naye|nai|nae)"
_PUT = r"(?:add|aid|ed|create|register|make|enter|jod\w*|daa?lo?|daa?lna|bana\w*|likho|chadha\w*)"
_WANTS = re.compile(
    rf"\b{_PUT}\b(?:\s+(?:a|an|the|ek|one|another|my|me|us|please))*\s+(?:{_NEW}\s+)?{_THING}\b"
    rf"|\b{_PUT}\b[^.]*?\b(?:new|naya|nayi|naye)\b(?!\s+(?:stock|maal|order))"
    rf"|\b{_NEW}\s+(?:\w+\s+){{0,2}}?{_THING}\b"
    rf"|^\s*(?:ek\s+)?{_THING}\s+{_PUT}\b",
    re.IGNORECASE,
)
# "New products this week" asks about them.
_ASKS = re.compile(r"\b(?:which|what|how|show|list|kitn\w+|kaun\w*|kya|dikha\w*|bata\w*)\b|\?", re.IGNORECASE)


def wants(said: str) -> bool:
    """Whether [said] asks for a product to be added to the list."""
    text = hearing.latin(said or "")
    return bool(_WANTS.search(text)) and not _ASKS.search(text)


# ---------------------------------------------------------------------------
# Reading one message
# ---------------------------------------------------------------------------

_PRICE_NAMES = _words("price rate daam dam bhav bhaav sell selling mrp keemat kimat bechte bechta दाम भाव रेट प्राइस कीमत बेचते")
_COST_NAMES = _words("cost buy buying bought purchase kharid khareed kharida kharidte lagat खरीद लागत खरीदा")
_COUNT_NAMES = _words("quantity qty stock count ginti total opening स्टॉक गिनती")
_JOINS = _words("is are = at of for hai hain ka ki ke ko mein me price daam का की के है में दाम")
_OF_ONE = _words("ka ki ke wala wali wale each का की के वाला वाली")
_WEIGHTS = _words("kg kgs kilo litre liter ltr l किलो केजी लीटर")
_SKIP = re.compile(
    r"\b(?:skip|later|leave it|not now|don'?t know|dont know|no idea|pata nah\w+|nah\w+ pata|maloom nah\w+|baad m\w+|"
    r"chho+d\w*|rehne do|blank)\b",
    re.IGNORECASE,
)
_NONE_LEFT = re.compile(r"\b(?:none|nil|zero|khatam|khatm|khali|nothing|out of stock|abhi nah\w+|(?:kuch|ek bhi) nah\w+)\b", re.IGNORECASE)

# Said around a name when asking for it to be added, and never part of it.
_AROUND = _words(
    "please pls nova hey hi ok okay add create register make enter put save a an the new another one more product products "
    "item items sku called named name names is it its this my our to in into on list shop catalog catalogue inventory app "
    "i want need can could you we let lets us me would like as with for and of "
    "naya nayi naye saman samaan saamaan cheez jodo jod jodna jodiye daalo dalo daal dal banao likho likh karo kar karna "
    "karni karke do de dena dijiye hai hain chahiye mujhe hume ek naam ka ki ke ko isko iska iski yeh ye yah woh wo aur "
    "नया नयी नई नए सामान प्रोडक्ट आइटम जोड़ो जोड़ जोड़ना डालो बनाओ लिखो करो कर करना दो दे है हैं चाहिए मुझे एक नाम का की "
    "के को इसको इसका इसकी यह ये वो और ऐड"
)
# At the end these belong to the name: "Fevicol MR", "Head & Shoulders".
_NAMED = re.compile(r"\b(?:called|named|name is|naam hai|naam)\b\s*[:\-]?\s*", re.IGNORECASE)


class Piece(NamedTuple):
    """One word as it was written, and its place among the plain words."""

    raw: str
    start: int
    end: int


def _pieces(said: str) -> Tuple[List[Piece], List[str]]:
    pieces, plain = [], []
    for raw in re.findall(r"[^\s,;।|]+", said):
        words = spoken_numbers.words_of(raw)
        pieces.append(Piece(raw.strip("\"'“”.!:?()"), len(plain), len(plain) + len(words)))
        plain += words
    return pieces, plain


def _place(said: str, facts: InventoryFacts, answering: bool) -> Tuple[Optional[str], str]:
    """The shop's own place named in [said], and the words that named it."""
    text = hearing.latin(said)
    low = text.lower()
    known = facts.known_locations
    for place in sorted(known, key=len, reverse=True):
        found = re.search(rf"(?<!\w){re.escape(place.lower())}(?!\w)", low)
        if found:
            return place, text[found.start():found.end()]
    # "शॉप फ्लोर", heard rather than spelled.
    heard = re.findall(r"\w+", low)
    for place in known:
        parts = re.findall(r"\w+", place.lower())
        for at in range(len(heard) - len(parts) + 1 if len(parts) > 1 else 0):
            if all(hearing.alike(w, p) >= 0.85 for w, p in zip(heard[at:], parts)):
                return place, " ".join(heard[at:at + len(parts)])
    if not answering:
        return None, ""
    spoken = [w for w in re.findall(r"\w+", low) if w not in {"mein", "me", "in", "at", "par", "pe", "to", "on", "hai", "the"}]
    if not spoken:
        return None, ""
    best, score = None, 0.0
    for place in known:
        parts = re.findall(r"\w+", place.lower())
        close = sum(max(hearing.alike(w, p) for p in parts) for w in spoken) / max(len(spoken), len(parts))
        if close > score:
            best, score = place, close
    # "Floor" is enough for "Shop Floor" when no other place has one.
    one_word = [p for p in known if any(hearing.alike(w, part) >= 0.9 for w in spoken for part in re.findall(r"\w+", p.lower()))]
    if best is not None and (score >= 0.8 or one_word == [best]):
        return best, ""
    return None, ""


with open(os.path.join(os.path.dirname(__file__), "known_brands.json"), encoding="utf-8") as _handle:
    _BRANDS: List[str] = json.load(_handle)


def _spelled(word: str) -> str:
    """A word of a name, as its maker spells it when it was said in Hindi."""
    if not hearing.is_devanagari(word):
        return word if re.search(r"[A-Z0-9]", word) else word[:1].upper() + word[1:]
    heard = hearing.latin(word)
    best = max(_BRANDS, key=lambda b: (hearing.alike(heard, b.lower()), -abs(len(b) - len(heard))))
    enough = 0.95 if len(heard) <= 3 else 0.85
    return best if hearing.alike(heard, best.lower()) >= enough else heard[:1].upper() + heard[1:]


def _name(pieces: Sequence[Piece], taken: Sequence[Tuple[int, int]], plain: Sequence[str]) -> str:
    """The words that are left once everything else has been explained."""
    def around(piece: Piece) -> bool:
        return all(w in _AROUND for w in plain[piece.start:piece.end])

    def spoken_for(piece: Piece) -> bool:
        return any(start < piece.end and piece.start < end for start, end in taken)

    runs: List[List[Piece]] = [[]]
    for piece in pieces:
        if spoken_for(piece):
            runs.append([])
        elif piece.raw:
            runs[-1].append(piece)
    for run in runs:
        while run and around(run[0]):
            run.pop(0)
        while run and around(run[-1]):
            run.pop()
        if run:
            # "100 gram" stays as it was written.
            name = " ".join(
                p.raw if at and re.fullmatch(r"\d+(?:\.\d+)?", run[at - 1].raw) else _spelled(p.raw)
                for at, p in enumerate(run)
            )
            name = re.sub(r"\bParle[ -](?:ji|g)\b", "Parle-G", name, flags=re.IGNORECASE)
            return name[:80]
    return ""


def read(said: str, facts: InventoryFacts, asking: str = "") -> Dict[str, Any]:
    """Whatever [said] tells about a product. A bare number answers [asking]."""
    found: Dict[str, Any] = {}
    said = (said or "").strip()
    pieces, plain = _pieces(said)
    taken: List[Tuple[int, int]] = []
    numbers = spoken_numbers.numbers_in(plain)
    counted = [n for n in numbers if n.dozens or n.after in COUNTED and n.after not in _WEIGHTS]

    def label(n: Number, names: frozenset) -> Optional[int]:
        """Where a word like "price" stands just before [n]."""
        at = n.start - 1
        while at >= 0 and n.start - at <= 3:
            if plain[at] in names:
                return at
            if plain[at] not in _JOINS and plain[at] not in MONEY:
                return None
            at -= 1
        return None

    def take(key: str, value: Any, start: int, end: int) -> None:
        if key not in found:
            found[key] = value
            taken.append((start, end))

    for n in numbers:
        end = n.end + 1 if n.after in MONEY | COUNTED | PACK_SIZE else n.end
        start = n.start - 1 if n.lead in MONEY else n.start
        digits = "".join(plain[n.start:n.end])
        if re.fullmatch(r"\d{8,14}", digits):
            take("barcode", digits, n.start, n.end)
            continue
        # "100 gram" is part of the name, and so is the 5 kg of a bag of atta.
        # "50 kg cheeni" is how much there is.
        a_bag = n.after in _WEIGHTS and (counted or asking in (NAME, TWIN) or asking == "" and n.value <= 10)
        if n.after in PACK_SIZE or a_bag and n not in counted:
            continue
        cost, price, count = label(n, _COST_NAMES), label(n, _PRICE_NAMES), label(n, _COUNT_NAMES)
        paid = n.after in MONEY or n.lead in MONEY
        later = plain[end] if end < len(plain) else ""
        bought = later in _COST_NAMES or (end + 1 < len(plain) and plain[end] in _JOINS and plain[end + 1] in _COST_NAMES)
        if cost is not None or bought:
            take("cost_price", n.value, cost if cost is not None else start, end + 1 if bought else end)
        elif price is not None:
            take("selling_price", n.value, price, end)
        elif paid:
            take("selling_price", n.value, start, end + 1 if later in _OF_ONE else end)
        elif count is not None or n.dozens or n.after in COUNTED:
            if n.value.is_integer():
                take("quantity", int(n.value), count if count is not None else n.start, end)
                if n.after in _WEIGHTS:
                    found["unit"] = "ltr" if n.after.startswith(("l", "ल")) else "kg"
        elif n.after in _OF_ONE and asking != NAME:
            take("selling_price", n.value, n.start, end + 1)
        elif asking == PRICE:
            take("selling_price" if "selling_price" not in found else "quantity",
                 n.value if "selling_price" not in found else int(n.value), n.start, end)
        elif asking == COUNT and n.value.is_integer():
            take("quantity", int(n.value), n.start, end)

    place, named_by = _place(said, facts, answering=asking == PLACE)
    if place:
        found["location"] = place
        if named_by:
            place_words = spoken_numbers.words_of(named_by)
            for at in range(len(plain) - len(place_words) + 1):
                if [hearing.latin(w) for w in plain[at:at + len(place_words)]] == place_words:
                    # With the "in" before it and the "mein" after it.
                    lead = at - 1 if at and plain[at - 1] in _words("in at to on into") else at
                    end = at + len(place_words)
                    if end < len(plain) and plain[end] in _words("mein me par pe में पर"):
                        end += 1
                    taken.append((lead, end))
    elif asking == PLACE and said and not taken:
        found["_location_guess"] = said[:40]

    text = hearing.latin(said).lower()
    for cat in facts.categories:
        if re.search(rf"(?<!\w){re.escape(cat['name'].lower())}(?!\w)", text):
            found["category_name"], found["category_id"] = cat["name"], cat["id"]
            break

    if asking in ("", NAME, TWIN):
        after_called = _NAMED.search(said) if asking != NAME else None
        # "Called Tata Salt": what comes after it. "Maggi naam ka": before it.
        name = ""
        if after_called and after_called.end() < len(said):
            rest, rest_plain = _pieces(said[after_called.end():])
            offset = len(plain) - len(rest_plain)
            name = _name(rest, [(s - offset, e - offset) for s, e in taken], rest_plain)
        name = name or _name(pieces, taken, plain)
        if len(name) > 1:
            found["name"] = name
    if asking == COUNT and "quantity" not in found and _NONE_LEFT.search(text):
        found["quantity"] = 0
    if _SKIP.search(text):
        found["_skip"] = True
        if asking in (PRICE, COUNT, PLACE, TWIN):
            found.pop("name", None)
    return found


# ---------------------------------------------------------------------------
# What to say
# ---------------------------------------------------------------------------


def _places(known: Sequence[str], hinglish: bool) -> str:
    shown = [f"**{p}**" for p in known[:8]]
    more = ("" if len(known) <= 8 else f" (aur {len(known) - 8})" if hinglish else f" (and {len(known) - 8} more)")
    if more or len(shown) < 2:
        return ", ".join(shown) + more
    return ", ".join(shown[:-1]) + (" ya " if hinglish else " or ") + shown[-1]


def _ask(key: str, draft: Dict[str, Any], facts: InventoryFacts, again: bool, hinglish: bool) -> str:
    name = f"**{draft.get('name', '')}**"
    sorry = ("Samajh nahi aaya. " if hinglish else "I did not understand. ") if again else ""
    if key == NAME:
        return "Is product ka naam kya hai?" if hinglish else "What is the name of the product?"
    if key == PRICE:
        if again:
            return sorry + ("Sirf daam likhiye. Jaise: 10. Ya likhiye: skip." if hinglish
                            else "Write only the price. Like: 10. Or write: skip.")
        if "quantity" not in draft:
            return (f"{name} ka daam kya hai, aur kitne hain?" if hinglish
                    else f"What is the price of {name}, and how many do you have?")
        return f"{name} kitne mein bechte hain?" if hinglish else f"What price do you sell {name} at?"
    if key == COUNT:
        if again:
            return sorry + ("Sirf ginti likhiye. Jaise: 20." if hinglish else "Write only how many. Like: 20.")
        return f"{name} kitne hain?" if hinglish else f"How many {name} do you have?"
    known = facts.known_locations
    rejected = str(draft.pop("_location_guess", "") or "").strip()
    if not known:
        return f"{name} kahan rakha hai?" if hinglish else f"Where do you keep {name}?"
    listed = _places(known, hinglish)
    if rejected:
        return (f"\"{rejected}\" naam ki jagah nahi mili. Kahan rakhna hai: {listed}?" if hinglish
                else f"I could not find a place called \"{rejected}\". Where do you keep it: {listed}?")
    return f"{name} kahan rakha hai: {listed}?" if hinglish else f"Where do you keep {name}: {listed}?"


def _size(text: str) -> Optional[Tuple[float, str]]:
    match = re.search(r"(\d+(?:\.\d+)?)\s*(kg|g|gm|gms|gram|grams|ml|l|ltr|litre|liter)\b", text or "", re.IGNORECASE)
    if not match:
        return None
    amount, unit = float(match.group(1)), match.group(2).lower()
    if unit == "kg":
        return amount * 1000, "g"
    if unit.startswith("g"):
        return amount, "g"
    return (amount, "ml") if unit == "ml" else (amount * 1000, "ml")


def twin(name: str, resolver: Any) -> Optional[ProductFact]:
    """The product already in the list that [name] is, if there is one."""
    def plain(text: str) -> List[str]:
        # "Fresh Apples (kg)" is what the shop calls "fresh apples".
        return sorted(spoken_numbers.words_of(re.sub(r"\([^)]*\)", " ", text)))

    found = resolver.resolve(name, limit=3)
    if found.status not in ("resolved", "ambiguous") or not found.candidates:
        return None
    close = found.candidates[0]
    if close.score < 0.9 and plain(close.name) != plain(name):
        return None
    ours, theirs = _size(name), _size(f"{close.name} {getattr(close.product, 'size', '') or ''}")
    if ours and theirs and ours != theirs:
        return None                              # another size is another product
    return close.product


def step(draft: Dict[str, Any], facts: InventoryFacts, resolver: Any, hinglish: bool = False) -> Tuple[str, bool]:
    """The next thing to ask about [draft], or ("", True) when it is complete.

    [draft] remembers what was asked, under keys that start with "_".
    """
    def ask(key: str) -> Tuple[str, bool]:
        # A question that was partly answered is a new question.
        shape = f"{key}:{'quantity' in draft}"
        tries = draft["_tries"] = draft.get("_tries", 0) + 1 if draft.get("_asked") == shape else 1
        draft["_asked"] = shape
        if tries > 2:
            draft.pop("_asked", None)
            draft.pop("_tries", None)
            if key == PRICE:
                draft["_no_price"] = True
            elif key == COUNT:
                draft["quantity"] = 0
            elif key == PLACE:
                draft["location"] = facts.known_locations[0] if facts.known_locations else ""
                draft["_placed"] = True
            return step(draft, facts, resolver, hinglish)
        return _ask(key, draft, facts, tries > 1, hinglish), False

    name = str(draft.get("name") or "").strip()
    if not name:
        return _ask(NAME, draft, facts, False, hinglish), bool(draft.update({"_asked": NAME}))

    if not draft.get("_told_twin"):
        same = twin(name, resolver)
        if same is not None:
            # Asked once. Whoever says the name again means it.
            draft["_asked"], draft["_twin"], draft["_told_twin"] = TWIN, same.id, True
            have = getattr(same, "quantity", 0)
            return (
                f"**{same.name}** aapki list mein pehle se hai. Abhi {have} hain. Kya isi mein aur jodna hai? "
                "Agar yeh alag product hai, to size ke saath poora naam likhiye." if hinglish else
                f"**{same.name}** is already in your list. You have {have}. Do you want to add more to it? "
                "If this is a different product, write its full name with the size.",
                False,
            )

    try:
        quantity: Optional[int] = int(draft["quantity"]) if draft.get("quantity") is not None else None
    except (TypeError, ValueError):
        quantity = None
        draft.pop("quantity", None)
    if quantity is not None and quantity < 0:
        draft.pop("quantity")
        return ("Ginti 0 se kam nahi ho sakti. Kitne hain?" if hinglish
                else "The count cannot be less than 0. How many do you have?"), False
    if not draft.get("selling_price") and not draft.get("_no_price"):
        return ask(PRICE)
    if quantity is None:
        return ask(COUNT)

    known = facts.known_locations
    place = str(draft.get("location") or "").strip()
    if place and known:
        match = next((p for p in known if p.lower() == place.lower()), None)
        if match is None:
            draft["_location_guess"] = place
            draft.pop("location")
            return ask(PLACE)
        draft["location"] = match
    elif not place and "location" not in draft:
        if len(known) == 1:
            draft["location"] = known[0]         # nowhere else it could be
        else:
            return ask(PLACE)

    wanted = str(draft.get("category_name") or "").strip()
    if wanted and facts.categories:
        cat = facts.category_by_name(wanted)
        if cat is None:
            # Not worth a question: it can be set later, and a wrong one hides
            # the product from the shop's own filters.
            draft.pop("category_name", None)
            draft.pop("category_id", None)
        else:
            draft["category_name"], draft["category_id"] = cat["name"], cat["id"]
    return "", True


def asked(draft: Dict[str, Any]) -> str:
    return str(draft.get("_asked") or "").split(":")[0]


def answer(draft: Dict[str, Any], said: str, facts: InventoryFacts) -> None:
    """Adds what [said] tells to [draft]."""
    asking = asked(draft)
    if asking == NAME and draft.get("name"):
        asking = ""
    fields = read(said, facts, asking=asking or ("" if not draft.get("name") else COUNT))
    skipped = fields.pop("_skip", False)
    if draft.get("name") and asking not in (NAME, TWIN):
        fields.pop("name", None)                 # settled; the rest is about it
    if skipped and asking == PRICE and "selling_price" not in fields:
        draft["_no_price"] = True
    if skipped and asking == COUNT and "quantity" not in fields:
        fields["quantity"] = 0
    if skipped and asking == PLACE and "location" not in fields:
        fields["location"] = facts.known_locations[0] if facts.known_locations else ""
        fields.pop("_location_guess", None)
    draft.update(fields)


def skips(draft: Dict[str, Any], said: str) -> bool:
    """"Skip" to the question that is open, which is not a no to all of it."""
    return asked(draft) in (PRICE, COUNT, PLACE) and bool(_SKIP.search(hearing.latin(said)))


def moved_on(draft: Dict[str, Any], said: str, facts: InventoryFacts) -> bool:
    """A question about something else, not an answer to ours."""
    text = hearing.latin(said)
    if not (hearing.is_question(text) and _ASKS.search(text)):
        return False
    # "Kya, 20 rupaye?" is still an answer.
    words = spoken_numbers.words_of(said)
    return not re.search(r"\d", said) and not any(
        n.dozens or n.after in MONEY | COUNTED for n in spoken_numbers.numbers_in(words)
    )


def clean(draft: Dict[str, Any]) -> Dict[str, Any]:
    """[draft] without its notes to itself."""
    return {k: v for k, v in draft.items() if not k.startswith("_")}


def card(draft: Dict[str, Any], hinglish: bool = False) -> str:
    """Everything that will be saved, before it is."""
    def row(english: str, hindi: str, value: Any) -> str:
        return f"| **{hindi if hinglish else english}** | {value} |"

    blank = "—"
    price, cost = draft.get("selling_price"), draft.get("cost_price")
    unit = draft.get("unit") or ""
    rows = [
        row("Name", "Naam", f"**{draft.get('name', '')}**"),
        row("Price", "Daam", f"**{money.money(float(price))}**" if price else blank),
        row("How many", "Kitne hain", f"**{draft.get('quantity', 0)}{' ' + unit if unit and unit != 'pcs' else ''}**"),
    ]
    if cost:
        rows.append(row("Buying price", "Kharid daam", money.money(float(cost))))
    if draft.get("location"):
        rows.append(row("Kept at", "Kahan rakha hai", draft["location"]))
    for english, hindi, key in (
        ("Type", "Kis tarah ka", "category_name"), ("Brand", "Company", "brand"), ("Size", "Size", "size"),
        ("Barcode", "Barcode", "barcode"), ("Supplier", "Supplier", "vendor_name"),
    ):
        if draft.get(key):
            rows.append(row(english, hindi, draft[key]))
    notes = []
    if not price:
        notes.append("Daam khaali hai. Abhi likh sakte hain, jaise: daam 20." if hinglish
                     else "The price is empty. You can write it now, like: price 20.")
    if draft.get("_placed") and draft.get("location"):
        notes.append(f"Maine ise **{draft['location']}** mein rakha hai. Badalna ho to jagah ka naam likhiye." if hinglish
                     else f"I put it at **{draft['location']}**. To change it, write the name of the place.")
    head = "### Sahi hai?" if hinglish else "### Is this right?"
    end = ("Save karne ke liye **Haan** likhiye. Kuch badalna ho to likhiye, jaise: daam 15." if hinglish
           else "Write **Yes** to save it. To change something, just write it, like: price 15.")
    table = "\n".join(["| | |", "| :--- | :--- |", *rows])
    return "\n\n".join([head, table, *(f"> {n}" for n in notes), end])


def change(args: Dict[str, Any], said: str, facts: InventoryFacts) -> Optional[Dict[str, Any]]:
    """[args] with the correction in [said] made to a card already shown, or
    None when it holds none: "price 15", "20 nahi 30", "naam Maggi Masala"."""
    fields = read(said, facts, asking="card")
    fields.pop("_skip", None)
    fields.pop("_location_guess", None)
    named = re.search(
        r"\b(?:name|naam)\b\s*(?:is|to|should be|hai|badal\w*|change\w*|=|:)*\s*(.{2,60})$", hearing.latin(said), re.IGNORECASE
    )
    if named:
        rest, plain = _pieces(named.group(1))
        name = _name(rest, [], plain)
        if name:
            fields["name"] = name
    known = {"name", "selling_price", "cost_price", "quantity", "unit", "location", "barcode", "category_name", "category_id"}
    fields = {k: v for k, v in fields.items() if k in known and args.get(k) != v}
    return {**args, **fields} if fields else None
