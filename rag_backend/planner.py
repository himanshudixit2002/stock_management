"""Turn a shopkeeper's sentence into a logical form the solver can run.

The answer bank in ``deterministic.py`` matches phrases. "Low stock in Dairy"
contains "low stock", so it returned every low item in the shop and quietly
dropped "in Dairy". This module reads the *whole* sentence instead: which names,
which conditions, which number, compared how.

Two rules keep it honest:

* **Every word is accounted for.** Tokens are marked as they are understood, and
  whatever is left over ends up in ``Query.unknown``. A plan that did not
  understand part of the question says so rather than answering a smaller one.
* **It only speaks up when it adds something.** ``Query.specific`` is true when
  the sentence carries a scope, a comparison, a number or a join. A plain "show
  low stock" is left to the answer bank, which already handles it well.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field, replace
from typing import Any, Dict, List, Optional, Sequence, Tuple

import naming
from facts import DEAD_STOCK_DEFAULT_DAYS, EXPIRY_SOON_DAYS, ProductFact
from knowledge_graph import KnowledgeGraph, Mention, words

MAX_PARTS = 4
MAX_LIMIT = 25


@dataclass
class Range:
    """A numeric condition: ``field`` between ``low`` and ``high``."""

    field: str
    low: Optional[float] = None
    high: Optional[float] = None
    # "above 100" leaves 100 itself out; "at least 100" keeps it.
    strict: bool = True

    def holds(self, value: Optional[float]) -> bool:
        if value is None:
            return False
        if self.low is not None and (value <= self.low if self.strict else value < self.low):
            return False
        if self.high is not None and (value >= self.high if self.strict else value > self.high):
            return False
        return True


@dataclass
class Query:
    """One question, as operations rather than words."""

    text: str
    # products | group | compare | lookup | receivables | buyers | purchases |
    # supplier_of | location_of | expiry_loss | unknown_scope
    kind: str = "products"
    # category | supplier | location | customer | name -> the names asked for
    scopes: Dict[str, List[str]] = field(default_factory=dict)
    products: List[ProductFact] = field(default_factory=list)
    statuses: List[str] = field(default_factory=list)
    window: Optional[int] = None
    ranges: List[Range] = field(default_factory=list)
    measures: List[str] = field(default_factory=list)
    agg: Optional[str] = None             # count | sum | avg
    group_by: Optional[str] = None
    order: Optional[str] = None           # asc | desc
    limit: Optional[int] = None
    exclude_customers: List[str] = field(default_factory=list)
    # "but not Dairy": the same kinds as scopes, taken away instead.
    excluded: Dict[str, List[str]] = field(default_factory=dict)
    unknown: List[str] = field(default_factory=list)
    # "beverges" -> "Beverages": said out loud so a wrong guess is visible.
    corrections: List[Tuple[str, str]] = field(default_factory=list)
    # An unknown word sits where a name goes: "in ___", "from ___".
    placed: bool = False
    specific: bool = False

    @property
    def narrower_than_read(self) -> bool:
        """It names a scope or a condition, and says something more about it.

        The answer bank would drop both, so it must not be given this one.
        """
        return bool(self.unknown) and not self.specific and bool(
            self.scopes or self.ranges or set(self.unknown) & _TURNS_IT_AROUND
        )

    @property
    def understood(self) -> bool:
        """Every word was accounted for, and together they ask something."""
        return self.specific or not self.unknown and bool(
            self.scopes or self.excluded or self.products or self.statuses or self.ranges
            or self.group_by
            or (self.order and self.measures) or self.kind != "products"
        )

    @property
    def nearly(self) -> bool:
        """One stray word, in a question that is otherwise clear.

        "Hat is low on stock" is a slip. "Low stock in Hats" is not: the word
        after "in" is the point of the question.
        """
        return (
            not self.specific
            and len(self.unknown) == 1
            # "Not", "why" and the like turn a question around. Leaving one out
            # answers the opposite of what was asked.
            and self.unknown[0] not in _TURNS_IT_AROUND
            and not self.placed
            and self.kind != "unknown_scope"
            and bool(self.statuses or self.ranges or (self.scopes and self.measures))
        )


# ---------------------------------------------------------------------------
# Vocabulary
# ---------------------------------------------------------------------------

_DIMENSIONS = {
    "category": r"(?:categor(?:y|ies)|types?|departments?|genres?)",
    "supplier": r"(?:suppliers?|vendors?|distributors?|wholesalers?)",
    "location": r"(?:locations?|shel(?:f|ves)|warehouses?|godowns?|stores?|racks?)",
    "customer": r"(?:customers?|part(?:y|ies)|clients?|buyers?)",
}

# Order matters: "low margin" before "low", "sabse kam" before "kam".
_STATUSES: Sequence[Tuple[str, str]] = (
    ("low_margin", r"(?:low|thin|poor|kam) margins?(?: (?:items?|products?|killers?))?|margin killers?"),
    ("loss", r"(?:sell(?:ing)?|sold|priced)?\s?(?:below|under) (?:the )?cost(?: price)?|at a loss|negative margins?|loss making"),
    ("expired", r"(?:already |have |has )*expired"),
    ("expiring", r"(?:going to |about to |will |set to |soon to )?expir(?:es?|ing|y)(?: soon| dates?| items?| stock| wale)*"),
    ("out", r"out of stock|sold out|stock ?outs?|(?:zero|nil|no) stock(?: left)?|(?:stock )?khatam(?: ho (?:gaya|gaye|gayi|chuk[aei]))?(?: hain?)?"),
    ("overstocked", r"over ?stock(?:ed)?|excess(?: stock| inventory)?|too much stock|surplus(?: stock)?"),
    ("dead", r"dead ?stock|(?:not|isn t|aren t|is not|are not) selling|no (?:sales|movement)|slow(?: |-)?mov(?:ing|ers?)|non moving|(?:has ?n ?t|have ?n ?t|hasn t|haven t|has not|have not|did ?n t|not) (?:been )?sold|unsold|nahi?n? bik\w*(?: rah\w*)?"),
    ("low", r"(?:running |going |chal rah\w* )?low(?: on| in)?(?: stocks?)?(?: levels?)?|(?:stock )?kam(?: stock| hai| hain| chal rah\w*(?: hain?)?)?|(?:below|under|beneath) (?:the |their |its |our )?(?:minimum|min|threshold|safety)(?: stock| level| threshold)?|running (?:short|out)|short on stock|understocked"),
    ("reorder", r"(?:need(?:s|ed)?(?: to)?(?: be)?|should (?:i|we)|must (?:i|we)|have to|to|kya|due for)?\s?(?:re ?order(?:ed|ing)?|re ?stock(?:ed|ing)?|replenish(?:ed|ing|ment)?|order(?:ed)?|buy|purchase|mangwan[aei])(?: (?:next|now|today|again|soon|karna|karne|karu[mn]?))*(?: hain?)?"),
    ("in_stock", r"(?:currently |still )?in stock"),
)

_MEASURES: Sequence[Tuple[str, str]] = (
    ("margin", r"margins?|profit(?:s|able|ability)?|mark ?up|munafa"),
    ("cost_value", r"(?:cost value|value at cost|worth at cost|capital(?: tied(?: up)?)?|(?:money )?invested|investment|paisa laga)"),
    ("cost", r"(?:cost|purchase|buying) (?:price|rate)s?|kharid(?: ka)?(?: daam| rate)?|costs?"),
    ("value", r"(?:stock |inventory |retail |total )?(?:value|valuation|worth)|keemat"),
    ("price", r"(?:selling |sale |retail )?(?:prices?|priced|rates?|mrp)|daam|kimat|kitne ka(?: hai)?"),
    ("sold", r"(?:units )?sold|sales?|sells?|selling|sellers?|bik(?:ta|te|ti|a|e|i)?(?: rah\w*)?|bikri|popular|demand|mov(?:ers?|ing|es)"),
    ("cover", r"days? of (?:cover|supply|stock)|cover|runway|how long(?: will| does| do| can)?|run(?:s|ning)? out|kitne din(?: chalega| chalegi)?"),
    ("threshold", r"thresholds?|minimum(?: level| stock)?|min(?: level| stock)|reorder (?:point|level)s?"),
    ("stock", r"stocks?|inventory|quantit(?:y|ies)|qty|units?|pieces?|pcs|on hand|maal|saman"),
)

_SUPERLATIVES: Sequence[Tuple[str, str, Optional[str]]] = (
    # direction, pattern, measure it implies
    ("desc", r"best(?: |-)?sell(?:ers?|ing)|top(?: |-)?sell(?:ers?|ing)|fast(?:est)?(?: |-)?(?:mov|sell)(?:ing|ers?)|most (?:sold|popular)|top movers?|sabse (?:tez|zy?ada|jyada) bik\w*(?: \w+)?", "sold"),
    ("desc", r"(?:most |more )?(?:expensive|costl(?:y|ier|iest)|pric(?:ey|iest|ier))|(?:sabse )?mehe?ng[aei]", "price"),
    ("asc", r"cheap(?:er|est)?|least expensive|(?:sabse )?sast[aei]", "price"),
    ("asc", r"slowest(?: |-)?(?:mov|sell)(?:ing|ers?)|worst(?: |-)?sell(?:ing|ers?)|least (?:sold|popular)", "sold"),
    ("desc", r"(?:the )?(?:most|highest|maximum|max|top|largest|biggest|greatest|best)|sabse (?:zy?ada|jyada|bada)|more|higher|better|bigger|larger", None),
    ("asc", r"(?:the )?(?:least|lowest|fewest|smallest|worst|bottom)|sabse kam|less|lower|fewer|smaller|worse", None),
)

_AGG: Sequence[Tuple[str, str]] = (
    ("avg", r"(?:on )?average|avg|mean|typical|ausat"),
    ("count", r"how many|(?:the )?(?:number|count) of|count|kitn[aei]"),
    ("sum", r"how much|(?:the )?(?:grand )?total|sum(?: of)?|overall|combined|altogether|kul(?: milakar)?"),
)

_OWED = (
    r"owe[sd]?|overdue|over due|outstanding|unpaid|receivables?|udha+r|"
    r"(?:payments? |paisa |paise )?(?:due|pending|baa?ki)(?: payments?)?|"
    r"(?:to )?collect(?:ions?)?|not paid"
)
_BOUGHT = r"(?:has |have |did |do |does )?(?:bought|buys?|purchased?|kharid\w*|ordered)(?: from (?:me|us))?|sold to|sell to"
_SUPPLIES = r"suppl(?:y|ies|ied|ying)(?: by| from| me| us)?|sourced from|deliver(?:s|ed)?(?: by)?|kaun (?:deta|supply)\w*(?: karta)?(?: hai)?"
_WHERE = r"where(?: is| are| s)?|which (?:shelf|location|godown|rack|warehouse)|kaha+n?(?: (?:hai|hain|rakha|pada|par))*"
_KEPT = r"(?:kept|stored|located|placed|lying|rakha|rakhe|pada)(?: hai)?"
_LOSS_IF = r"(?:(?:will|would|do|could|can) )?(?:i |we )?(?:lose|losing|lost|loss|waste|write off|at risk|nuksaa?n)(?: hoga)?"

_EXCEPT = r"(?:but )?(?:not|except(?: for)?|excluding|without|besides|apart from|other than|chhod ?kar)(?: in| from| at| the| any)*"
_TURNS_IT_AROUND = set(
    "not no never without except excluding besides apart than why kyu kyun kyon unless instead".split()
)
_PAST_PURCHASE = r"(?:did|have|had) (?:i|we) (?:buy|bought|order|ordered|purchased?)"

_NOT_IN_GRAPH = (
    r"(?:pending |open |recent |all |my )*(?:purchase|sales?|work) orders?|pending orders?|pos?"
    r"|(?:order|audit|action|transaction|activity) (?:logs?|history)|ledger|quotations?|estimates?|gst\w*|tax(?:es)?"
)

# Words that carry no condition. Anything outside this list and everything above
# is something the planner did not understand.
_NEUTRAL = set(
    """
    a an the this that these those my our your me i we us you it its their them they he she
    is are was were be been being am do does did done has have had having will would can could should
    shall may might must please pls kindly just only also too and or but if so then than as of for to
    in on at by with from into about per each every any all some there here where which what who whom
    whose how when everything anything s t re ve ll d m let get give show list tell find see view check display want
    need know look like help say explain
    product products item items sku skus goods things thing stuff ones one name names detail details
    info information data list table chart graph report right now currently today present latest live
    actually really still already yet ever again back up down over left available total currently
    shop business inventory company workspace system catalog catalogue record records
    many much more most money amount balance paisa paise total sum kul
    hai hain ho hota hote tha the ka ki ke ko se mein me main par pe aur ya kya kaun kaunsa kaunse
    kaunsi kon konsa kis kiska kiske kitna kitne kitni mera meri mere mujhe hamara humara apna apne
    dikhao dikha dikhaiye batao bata bataiye bolo do dena karo kar raha rahe rahi wala wale wali
    abhi sab saare saara sabhi bhai ji yaar nova hey hi hello ok okay thanks
    rupees rupee rs inr percent
    """.split()
)

# After "in"/"from", these are a time or a manner — not a place we failed to find.
_NOT_A_PLACE = set(
    """
    advance bulk cash credit day days detail details english fact full general hand hindi hinglish hour
    hours month months order particular person priority queue rank short stock stocks store terms time
    today tomorrow total trouble units warehouse week weeks year years yesterday
    """.split()
)

_QUESTION_START = (
    r"(?:what|whats|which|who|whom|whose|how|when|where|why|show|list|tell|give|find|is|are|do|does|"
    r"can|should|will|kya|kaun\w*|kitn\w*|kis\w*|kab|kaha\w*|kaise|dikha\w*|bata\w*|compare|total|average|top|any)"
)
_SPLIT = re.compile(
    r"\s*[?;]+\s*|\s*[.!]\s+|\s*\n+\s*"
    rf"|\s*,?\s+(?:and also|and then|as well as|and|also|plus|aur|tatha|along with)\s+(?=(?:also |then |please )*{_QUESTION_START}\b)"
    rf"|\s*,\s*(?={_QUESTION_START}\b)",
    re.IGNORECASE,
)

_WRITE_VERB = (
    r"(?:add|deduct|remove|reduce|increase|decrease|restock|update|set|create|make|raise|draft|place|"
    r"order|reorder|transfer|move|shift|audit|receive|received|sell|mark|delete|change|adjust|top up|"
    r"badha\w*|ghata\w*|daal\w*|nikaal\w*|hata\w*|mangwa\w*)"
)
_WRITE_START = re.compile(
    rf"^(?:(?:please|pls|kindly|ok|okay|hey|nova|now|also|and|just|"
    rf"(?:can|could|would|will) you|i want to|i need to|let s|lets)\s+)*{_WRITE_VERB}\b"
)
_HINGLISH_WRITE = re.compile(
    r"\b(?:add|order|restock|remove|deduct|transfer|update|set)\s+(?:kar\s?(?:do|de|dena|na|o)|karo|karna)\b(?! hai| chahiye)"
    r"|\b(?:badha|ghata|daal|dal|nikaal|nikal|hata|mangwa)\s?(?:o|do|de|dena|lo)\b"
)
# "Make a list of…" and "update me on…" ask to be told something.
_NOT_A_WRITE = re.compile(
    r"^(?:(?:please|can you|could you)\s+)*(?:update me|(?:make|create|draft|raise)\s+(?:me\s+)?(?:a\s+|the\s+)?"
    r"(?:\w+\s+)?(?:list|report|table|chart|graph|summary)|order (?:log|history|status)|sell(?:s|ing|er)\b)"
)
_FOLLOW_UP = re.compile(
    r"^(?:(?:ok|okay|and|aur|so|now|but|then)\s+)*"
    r"(?:(?:what|how) about|same (?:thing )?(?:for|in|but)|(?:now )?(?:for|in|from|by|only|just)|and|aur)\b"
    # "In which place is it" and "from now on" start something of their own.
    r"(?! (?:which|what|how|now|today)\b)"
)


def is_write(question: str) -> bool:
    """Whether this tells Nova to change something, rather than asking."""
    text = " ".join(words(question))
    if _NOT_A_WRITE.match(text):
        return False
    return bool(_WRITE_START.match(text) or _HINGLISH_WRITE.search(text))


def is_follow_up(question: str) -> bool:
    """Whether this only makes sense after an earlier question."""
    text = " ".join(words(question))
    return bool(text) and len(text.split()) <= 9 and bool(_FOLLOW_UP.match(text))


def split_questions(question: str) -> List[str]:
    """"What's low and who owes me?" is two questions."""
    parts = [p.strip(" ,.;?!") for p in _SPLIT.split(question or "") if p]
    parts = [p for p in parts if p]
    # "If Sharma pays, how much is left?" is one question with a condition.
    if len(parts) > 1 and re.match(r"(?:if|agar|after|once|when|suppose)\b", parts[0], re.I):
        parts = [f"{parts[0]}, {parts[1]}", *parts[2:]]
    return parts[:MAX_PARTS]


# ---------------------------------------------------------------------------
# Reading one sentence
# ---------------------------------------------------------------------------

_SYMBOLS = (
    (r"₹|\brs\.?(?=\s*\d)|\binr\b|\$", " rupees "),
    (r"%", " percent "),
    (r">=|≥", " at least "),
    (r"<=|≤", " at most "),
    (r">", " above "),
    (r"<", " below "),
    (r"['’]", " "),
)


class _Reader:
    """A sentence, and which of its words have been understood so far."""

    def __init__(self, text: str):
        raw = text or ""
        for pattern, plain in _SYMBOLS:
            raw = re.sub(pattern, plain, raw, flags=re.IGNORECASE)
        self.tokens = words(raw)
        self.text = " ".join(self.tokens)
        self.used = [False] * len(self.tokens)
        self._at: List[int] = []
        position = 0
        for token in self.tokens:
            self._at.append(position)
            position += len(token) + 1

    def _span(self, match: re.Match) -> range:
        first = next((i for i, at in enumerate(self._at) if at >= match.start()), 0)
        last = max((i for i, at in enumerate(self._at) if at < match.end()), default=first)
        return range(first, last + 1)

    def take(self, pattern: str) -> Optional[re.Match]:
        """The first unread match of [pattern], marked as read."""
        compiled = re.compile(rf"(?<!\S)(?:{pattern})(?!\S)")
        # Tried from every word rather than with finditer: once "total" is read,
        # "total value" no longer fits, but "value" on its own still does.
        for at in self._at:
            match = compiled.match(self.text, at)
            if not match or not match.group(0).strip():
                continue
            span = self._span(match)
            if not any(self.used[i] for i in span):
                self.mark(span)
                return match
        return None

    def mark(self, span: Sequence[int]) -> None:
        for i in span:
            self.used[i] = True

    def left(self) -> List[int]:
        return [
            i
            for i, token in enumerate(self.tokens)
            if not self.used[i] and token not in _NEUTRAL
        ]


def _take_window(reader: _Reader) -> Optional[int]:
    match = reader.take(
        r"(?:(?:in|within|for|over|during)\s)?(?:the\s)?(?:(?:next|last|past|coming|agle|pichh?le)\s)?"
        r"(?P<n>\d+)\s(?P<unit>days?|din|weeks?|hafte|months?|mahine)(?:\s(?:mein|me|se))?"
    )
    if match:
        scale = {"w": 7, "h": 7, "m": 30}.get(match["unit"][0], 1)
        return max(1, min(365, int(match["n"]) * scale))
    for days, pattern in (
        (0, r"(?:by )?(?:today|aaj)"),
        (1, r"(?:by )?(?:tomorrow|kal)"),
        (7, r"(?:in |within )?(?:the )?(?:this|next|coming|is|agle|a) (?:week|hafte)"),
        (30, r"(?:in |within )?(?:the )?(?:this|next|coming|is|agle|a) (?:month|mahine)"),
    ):
        if reader.take(pattern):
            return days
    return None


_NUMBER = r"(?:rupees )?(?P<{0}>\d+(?:\.\d+)?)(?P<{0}k> ?(?:k|thousand|hazaa?r|lakhs?))?"
_RANGE_UNIT = r"(?:\s(?P<unit>rupees|percent|units?|pcs|pieces?|days?|din))?"
_ABOVE = r"(?:above|over|more than|greater than|higher than|exceeding|costlier than|se zy?ada|se jyada|se upar)"
_BELOW = r"(?:below|under|less than|lower than|fewer than|cheaper than|within|se kam|se neeche)"
_AT_LEAST = r"(?:at least|minimum of|min of|or more)"
_AT_MOST = r"(?:at most|up ?to|maximum of|max of|not more than)"


def _amount(match: re.Match, name: str) -> float:
    value = float(match[name])
    scale = (match[f"{name}k"] or "").strip()
    if scale.startswith("lakh"):
        return value * 100_000
    return value * 1000 if scale else value


def _take_range(reader: _Reader) -> Optional[Tuple[Range, Optional[str]]]:
    """The numeric condition and the unit it was said in."""
    low, high = _NUMBER.format("low"), _NUMBER.format("high")
    match = reader.take(rf"(?:between|from) {low}(?: rupees)? (?:and|to) {high}{_RANGE_UNIT}")
    if match:
        a, b = sorted((_amount(match, "low"), _amount(match, "high")))
        return Range("", a, b, strict=False), _unit(match)
    for pattern, side, strict in (
        (_AT_LEAST, "low", False),
        (_AT_MOST, "high", False),
        (_ABOVE, "low", True),
        (_BELOW, "high", True),
    ):
        number = _NUMBER.format("n")
        match = reader.take(rf"{pattern} {number}{_RANGE_UNIT}") or reader.take(
            rf"{number}{_RANGE_UNIT} {pattern}"
        )
        if match:
            value = _amount(match, "n")
            found = Range("", strict=strict)
            setattr(found, side, value)
            return found, _unit(match)
    return None


def _unit(match: re.Match) -> Optional[str]:
    if "rupees" in match.group(0):
        return "rupees"
    return match.groupdict().get("unit")


def _range_field(unit: Optional[str], measures: List[str]) -> str:
    named = next((m for m in measures if m != "stock"), None)
    if unit and unit.startswith(("unit", "pc", "piece")):
        return "sold" if "sold" in measures else "stock"
    if unit == "percent":
        return "margin"
    if unit and unit.startswith(("day", "din")):
        return "cover"
    if named:
        return named
    if unit == "rupees":
        return "price"
    return "stock" if "stock" in measures else "price"


def _dedupe(values: List[str]) -> List[str]:
    return list(dict.fromkeys(values))


def read(text: str, graph: KnowledgeGraph) -> Query:
    """Parse one question. Always returns a query; check ``specific``."""
    r = _Reader(text)
    q = Query(text=(text or "").strip())
    if not r.tokens:
        return q
    elsewhere = r.take(_NOT_IN_GRAPH)
    if elsewhere:
        # Orders and logs live outside the snapshot. "Pending purchase orders"
        # must not be read as money that is pending.
        q.unknown = elsewhere.group(0).split()
        return q

    past = r.take(_PAST_PURCHASE)
    if past:
        # What was bought is in the purchase invoices, not in what needs buying.
        q.unknown = past.group(0).split()
        return q

    # Before names are linked, because "which godown has the most" means the
    # dimension even in a shop with a shelf called Godown.
    asked_dimension = None
    for dimension, pattern in _DIMENSIONS.items():
        if r.take(rf"(?:by|per|each|every|across|har) (?:the )?{pattern}|{pattern} ?wise"):
            q.group_by = dimension
            break
    if q.group_by is None:
        for dimension, pattern in _DIMENSIONS.items():
            asked = r.take(
                rf"(?:which|what|kis|kaun ?s[aei]|kon ?s[aei]|top(?: (?P<n>\d{{1,2}}))?|best|biggest|worst|smallest) {pattern}"
            )
            if asked:
                asked_dimension = dimension
                # "Best customer" ranks as well as naming what to rank.
                ranking = re.match(r"top|best|biggest|(worst|smallest)", asked.group(0))
                if ranking:
                    q.order = "asc" if ranking[1] else "desc"
                    q.limit = int(asked["n"]) if asked["n"] else None
                break

    supplying = r.take(_SUPPLIES)
    buying = r.take(_BOUGHT) if asked_dimension == "customer" or re.search(
        r"\bwho\b|\bkisne\b|\bsold to\b|\bsell to\b", r.text
    ) else None

    prefer: List[str] = []
    if supplying or asked_dimension == "supplier" or re.search(
        r"\b(?:supplier|vendor|distributor)\b", r.text
    ):
        prefer.append("supplier")
    owed_hint = re.search(rf"(?<!\S)(?:{_OWED}|pays?|paid)(?!\S)", r.text)
    if owed_hint or buying:
        prefer.append("customer")
    mentions = _link(r, graph, prefer, q)

    # "If Sharma pays, how much is still overdue?"
    customers = [m.name for m in mentions if m.kind == "customer"]
    if customers and r.take(r"if .{0,40}?(?:pays?|paid)(?: me| us| up)?|after .{0,40}? pays?"):
        q.exclude_customers = customers
        customers = []
    elif customers and re.search(r"\bif\b.*\bpa(?:y|ys|id)\b", r.text):
        r.take(r"pays?(?: me| us| up)?|paid")
        q.exclude_customers = customers
        customers = []

    owed = r.take(_OWED)
    losing = r.take(_LOSS_IF) if re.search(r"expir", r.text) else None
    if losing:
        r.take(r"(?:is |are )?(?:not|isn t|aren t|never) (?:sold|used|cleared|sell)")

    q.window = _take_window(r)
    r.take(r"\d+ (?:rupees )?(?:notes?)")

    # A leading "3 cheapest" or "top 3" is a limit, never a price.
    count = r.take(r"(?:the )?(?:top|bottom|first|best|worst) (?P<n>\d{1,2})")
    if count:
        q.limit = int(count["n"])
        q.order = "asc" if re.search(r"bottom|worst", count.group(0)) else "desc"
    else:
        ahead = re.search(
            r"(?<!\S)(?P<n>\d{1,2})(?= (?:most|least|cheapest|highest|lowest|best|worst|biggest|largest|slowest|fastest|costliest|top))",
            r.text,
        )
        if ahead and r.take(rf"{ahead['n']}(?= (?:most|least|cheapest|highest|lowest|best|worst|biggest|largest|slowest|fastest|costliest|top))"):
            q.limit = int(ahead["n"])

    found_range = _take_range(r)
    if found_range:
        # "Above 100 and below 200" is one range said in two halves.
        other = _take_range(r)
        if other:
            first, second = found_range[0], other[0]
            first.low = first.low if first.low is not None else second.low
            first.high = first.high if first.high is not None else second.high
    implied = None
    for direction, pattern, measure in _SUPERLATIVES:
        if r.take(pattern):
            q.order, implied = direction, measure
            break

    for status, pattern in _STATUSES:
        if status == "reorder" and buying:
            continue
        if r.take(pattern):
            q.statuses.append(status)
    if "in_stock" in q.statuses and len(q.statuses) > 1:
        q.statuses.remove("in_stock")

    for agg, pattern in _AGG:
        if r.take(pattern):
            q.agg = q.agg or agg
    for measure, pattern in _MEASURES:
        if r.take(pattern):
            q.measures.append(measure)
    if implied:
        q.measures.insert(0, implied)
    q.measures = _dedupe(q.measures)

    if found_range:
        condition, unit = found_range
        condition.field = _range_field(unit, q.measures)
        q.ranges.append(condition)

    if "cover" in q.measures:
        r.take(r"last(?:s|ing)?")
    comparing = r.take(r"compare(?:d)?(?: to| with)?|vs|versus|difference(?: between)?|against|or")
    where = r.take(_WHERE)
    r.take(_KEPT)
    if q.group_by is None and asked_dimension is None:
        for dimension, pattern in _DIMENSIONS.items():
            if r.take(pattern):
                asked_dimension = dimension
                break

    _shape(q, mentions, customers, asked_dimension, bool(owed), bool(losing), bool(buying),
           bool(supplying), bool(where), bool(comparing), r)
    q.unknown = [r.tokens[i] for i in r.left()]
    _judge(q, r, graph, mentions)
    return q


def _link(r: _Reader, graph: KnowledgeGraph, prefer: List[str], q: Query) -> List[Mention]:
    read_already = {i for i, used in enumerate(r.used) if used}
    plain = {i for i, t in enumerate(r.tokens) if t in _NEUTRAL or t in _DOMAIN}
    everything = graph.link(r.tokens, prefer, read_already)

    # A name of several words may contain an everyday one ("Low Fat Milk"), as
    # long as it is not made of nothing else.
    mentions = [
        m for m in everything
        if m.end - m.start > 1
        and (m.kind != "product" or set(range(m.start, m.end)) - plain)
    ]
    blocked = read_already | plain | {i for m in mentions for i in range(m.start, m.end)}
    mentions += [m for m in graph.link(r.tokens, prefer, blocked) if m.end - m.start == 1]
    # A shelf called Godown or Store: the graph only offers an everyday word as
    # a name where the grammar points at one ("in Godown").
    mentions += [
        m for m in everything
        if m.kind != "product"
        and m.end - m.start == 1
        and m.start in plain
        and not any(o.start <= m.start < o.end for o in mentions)
    ]
    for m in mentions:
        r.mark(range(m.start, m.end))
    return sorted(mentions, key=lambda m: m.start)


def _shape(
    q: Query,
    mentions: List[Mention],
    customers: List[str],
    dimension: Optional[str],
    owed: bool,
    losing: bool,
    buying: bool,
    supplying: bool,
    where: bool,
    comparing: bool,
    r: _Reader,
) -> None:
    """Decide what kind of question the pieces add up to."""
    left_out = False
    for m in mentions:
        if m.kind in {"category", "supplier", "location"}:
            left_out = _excluded(r, m, carry_on=left_out)
            names = (q.excluded if left_out else q.scopes).setdefault(m.kind, [])
            if m.name not in names:
                names.append(m.name)
    if customers:
        q.scopes["customer"] = _dedupe(customers)

    singles = [m for m in mentions if m.kind == "product" and len(m.products) == 1]
    families = [m for m in mentions if m.kind == "product" and len(m.products) > 1]
    seen = set()
    for m in singles:
        if m.products[0].id not in seen:
            seen.add(m.products[0].id)
            q.products.append(m.products[0])
    if families:
        q.scopes["name"] = _dedupe([m.name for m in families])

    if owed and not q.products:
        q.kind = "receivables"
        q.specific = bool(customers or q.exclude_customers) or bool(q.agg == "count" or q.order)
        return
    if buying or (dimension == "customer" and q.products):
        q.kind = "buyers" if q.products else "purchases"
        q.specific = bool(q.products or customers)
        return
    if dimension == "customer" and not customers and (q.order or q.agg == "count"):
        q.kind = "customers"
        q.specific = True
        return
    if customers and not q.products:
        q.kind = "purchases"
        q.specific = True
        return
    if losing and "expiring" in q.statuses:
        q.kind = "expiry_loss"
        q.specific = True
        return
    if q.products and (supplying or dimension == "supplier") and not q.statuses:
        q.kind = "supplier_of"
        q.specific = True
        return
    if q.products and (where or dimension == "location") and not q.statuses:
        q.kind = "location_of"
        q.specific = True
        return
    if len(q.products) > 1 or (q.products and families and comparing):
        q.kind = "compare"
        q.specific = True
        return
    if len(q.products) == 1:
        q.kind = "lookup"
        if q.agg in {"count", "sum"} and not q.measures and not q.statuses:
            q.measures = ["stock"]
        # Price, stock and margin of one product are what the answer bank does
        # well; the joins and the rest of its numbers are not in it at all.
        beyond = set(q.measures) - {"price", "margin", "stock", "cost"}
        q.specific = bool(beyond or len(q.measures) > 1 or q.scopes.get("location") or (q.statuses and set(q.statuses) - {"in_stock"}))
        return

    if dimension in {"category", "supplier", "location"} and q.group_by is None and (
        q.order or q.statuses or q.measures or q.ranges
    ):
        q.group_by = dimension
        # "Which supplier has low stock?" ranks by how much of it they have.
        q.order = q.order or "desc"
    if q.group_by is None and (comparing or len(q.measures) > 0 or q.agg):
        # "Dairy vs Snacks", "value of Dairy and Snacks" — one line each.
        for kind in ("category", "supplier", "location"):
            if len(q.scopes.get(kind, [])) > 1:
                q.group_by = kind
                break
    if q.group_by and q.group_by != "customer":
        q.kind = "group"
        q.specific = True
        return

    if set(q.scopes) == {"name"} and not (
        q.statuses or q.ranges or q.order or q.agg in {"sum", "avg"}
        or re.search(r"\b(?:products?|items?|all|which|every|list|sab|saare|sabhi)\b", r.text)
    ):
        # "How many Cannula do I have?" with two Cannulas means one of them. The
        # answer bank asks which; adding them up would be an answer to neither.
        return

    superlative_beyond_bank = q.order and set(q.measures) - {"stock", "sold"}
    # The bank reads "in 7 days" and "this week", and takes anything else for 30.
    odd_window = q.window is not None and "expiring" in q.statuses and not re.search(
        r"\d+ (?:days?|din)\b|\b(?:this|next|is|agle) (?:week|hafte)\b", r.text
    )
    q.specific = bool(
        q.scopes
        or q.excluded
        or odd_window
        or q.ranges
        or len(q.statuses) > 1
        or q.agg == "avg"
        or (q.agg == "count" and (q.statuses or q.ranges))
        or (q.agg == "sum" and q.statuses)
        or superlative_beyond_bank
        or (q.statuses == ["in_stock"])
        or (q.statuses == ["loss"])
    )


def _excluded(r: _Reader, m: Mention, carry_on: bool) -> bool:
    """Whether this name is being ruled out: "except Snacks and Dairy"."""
    before = " ".join(r.tokens[max(0, m.start - 4) : m.start])
    found = re.search(rf"(?<!\S)(?:{_EXCEPT})$", before)
    if found:
        size = len(found.group(0).split())
        r.mark(range(m.start - size, m.start))
        return True
    return carry_on and bool(re.search(r"(?:^|\s)(?:and|or|aur)$", before))


def _judge(q: Query, r: _Reader, graph: KnowledgeGraph, mentions: List[Mention]) -> None:
    """Decide what the words nobody claimed mean for this plan."""
    if not q.unknown:
        return
    # A near miss on a name the shop does use.
    leftovers = r.left()
    for i in leftovers:
        token = r.tokens[i]
        near = graph.closest(token)
        if near and near != token:
            q.corrections.append((token, near))
    if q.corrections and len(q.corrections) == len(leftovers):
        return
    q.corrections = []

    # "How much does Verma owe me", with no Verma on the books.
    if q.kind == "receivables" and not q.scopes and len(leftovers) <= 3:
        before = r.tokens[leftovers[0] - 1] if leftovers[0] else ""
        after = " ".join(r.tokens[leftovers[-1] + 1 :][:2])
        if before in {"does", "do", "did", "has", "is", "will"} and re.match(
            rf"(?:still |not )?(?:{_OWED}|pay)", after
        ):
            q.kind = "unknown_customer"
            q.specific = True
            return

    # "low stock in Electronics" where nothing is called Electronics. Answering
    # for the whole shop would look like an answer about Electronics.
    asks = q.statuses or q.measures or q.agg or q.ranges
    placed = [
        i
        for i in leftovers
        if i > 0
        and r.tokens[i - 1] in {"in", "from", "by", "at"}
        and r.tokens[i] not in _NOT_A_PLACE
        and not r.tokens[i][0].isdigit()
    ]
    q.placed = bool(placed)
    if asks and placed and len(leftovers) <= 3 and not q.scopes:
        q.kind = "unknown_scope"
        q.unknown = [r.tokens[i] for i in leftovers if i >= placed[0]]
        q.specific = True
        return
    q.specific = False


# Single words that are inventory vocabulary, so never on their own a product.
_DOMAIN = set(
    """
    average avg baki baaki best biggest bottom buy buyer buyers capital category categories cheap cheaper
    cheapest client clients collect combined compare cost costly costs count cover customer customers daam
    day days dead demand difference din due excess expensive expire expired expires expiring expiry fastest
    fewer fewest godown high higher highest kam khatam kimat large largest least less location locations
    loss lose low lower lowest margin margins max maximum min minimum money month months moving mrp
    munafa number order out outstanding overdue overstock overstocked owe owes paid pay payment pays
    pending percent pieces pcs price priced prices profit profits purchase qty quantity rack rate rates
    receivable receivables reorder restock retail rupees running sale sales sell seller sellers selling
    sells shelf shelves shop short sold sasta stock stocks store stores sum supplier suppliers supplies
    supply surplus threshold thresholds today tomorrow top total udhaar unit units unpaid value vendor
    vendors versus vs warehouse week weeks worst worth zyada jyada
    """.split()
)


# ---------------------------------------------------------------------------
# Context carried between questions
# ---------------------------------------------------------------------------

_REFERS_BACK = re.compile(r"\b(?:their|them|those|these|its|it|they|unka|unki|unke|inka|inki|inke|iska|uska)\b", re.I)


def carry(previous: Optional[Query], current: Query) -> Query:
    """Complete [current] from the question before it.

    "How many Dairy items are low, and what's their value?" — *their* is Dairy
    and low. "Which category has the most stock, and which has the least?" — the
    second half names neither a category nor stock.
    """
    if previous is None or previous.kind == "unknown_scope":
        return current
    bare = not (
        current.scopes or current.excluded or current.products or current.statuses or current.ranges
        or current.group_by or current.exclude_customers
    )
    if not bare or current.unknown or current.kind == "receivables":
        return current
    refers = bool(_REFERS_BACK.search(current.text))
    if current.order and not current.measures and not current.agg:
        return replace(
            previous, text=current.text, order=current.order,
            limit=current.limit or previous.limit, specific=True,
        )
    if refers and (current.measures or current.agg):
        return replace(
            previous,
            text=current.text,
            measures=current.measures or previous.measures,
            agg=current.agg or ("sum" if current.measures and not previous.products else None),
            order=current.order,
            limit=current.limit,
            specific=True,
        )
    return current


def follow(previous: Optional[Query], current: Query) -> Query:
    """Apply "what about Snacks?" to the last question asked."""
    if previous is None or current.unknown or previous.kind == "unknown_scope":
        return current
    if current.products and (current.measures or current.statuses):
        # "And its price?", once the pronoun is a name, needs nothing from before.
        return current
    if current.products and previous.kind in {"lookup", "supplier_of", "location_of", "buyers"}:
        return replace(previous, text=current.text, products=current.products, specific=True)
    changed = {
        k: v
        for k, v in {
            "scopes": {**previous.scopes, **current.scopes} if current.scopes else None,
            "excluded": current.excluded or None,
            "statuses": current.statuses or None,
            "ranges": current.ranges or None,
            "window": current.window,
            "measures": current.measures or None,
            "group_by": current.group_by,
            "order": current.order,
            "limit": current.limit,
            "agg": current.agg,
        }.items()
        if v is not None
    }
    if not changed or current.products or previous.products:
        return current
    if current.scopes:
        # A single new category answers for that category, not a side-by-side.
        if previous.kind == "group" and previous.group_by in current.scopes:
            changed.setdefault("group_by", None)
            changed["kind"] = "products"
    merged = replace(previous, text=current.text, specific=True, **changed)
    if merged.group_by:
        merged.kind = "group"
    return merged


@dataclass
class Plan:
    """A whole message: one query per question in it."""

    queries: List[Query]
    question: str = ""

    @property
    def specific(self) -> bool:
        return any(q.specific for q in self.queries)

    @property
    def multipart(self) -> bool:
        return len(self.queries) > 1


def plan(
    question: str,
    graph: KnowledgeGraph,
    history: Optional[List[Dict[str, Any]]] = None,
) -> Plan:
    """Read a message, splitting it and completing it from context."""
    queries: List[Query] = []
    previous: Optional[Query] = None
    asked = question
    question = naming.hold(question, graph.facts)
    for part in split_questions(question):
        query = _corrected(read(part, graph), graph)
        if previous is not None and _only_names(previous) and not (query.scopes or query.products):
            # "Dairy or Snacks, which sells more?" — the comma is not a break.
            queries.pop()
            query = _corrected(read(f"{previous.text} {part}", graph), graph)
            previous = None
        query = carry(previous, query)
        queries.append(query)
        previous = query

    if len(queries) == 1 and is_follow_up(question):
        earlier = _last_question(history, graph)
        queries = [follow(earlier, queries[0])]
    if question != asked:
        for query in queries:
            query.text = naming.release(query.text, graph.facts)
            query.unknown = [naming.release(w, graph.facts) for w in query.unknown]
    return Plan(queries, asked)


def _only_names(query: Query) -> bool:
    return bool(len(query.products) > 1 or any(len(v) > 1 for v in query.scopes.values())) and not (
        query.measures or query.statuses or query.agg or query.ranges or query.order
    )


def _corrected(query: Query, graph: KnowledgeGraph) -> Query:
    """Re-read a question with its typos replaced by the shop's own words."""
    if not query.corrections:
        return query
    text = query.text
    for wrong, right in query.corrections:
        text = re.sub(rf"\b{re.escape(wrong)}\b", right, text, flags=re.IGNORECASE)
    fixed = read(text, graph)
    fixed.text, fixed.corrections = query.text, query.corrections
    return fixed


def _last_question(
    history: Optional[List[Dict[str, Any]]], graph: KnowledgeGraph
) -> Optional[Query]:
    """The last thing asked, with earlier follow-ups already applied to it."""
    asked = [
        str(m.get("content") or "")
        for m in history or []
        if str(m.get("role") or "").lower() == "user"
    ][-4:]
    current: Optional[Query] = None
    for text in asked:
        text = naming.hold(text, graph.facts)
        parts = split_questions(text)
        if not parts:
            continue
        query = _corrected(read(parts[-1], graph), graph)
        current = follow(current, query) if is_follow_up(text) else query
    return current


def window_for(query: Query, status: str) -> int:
    if query.window is not None:
        return query.window
    return EXPIRY_SOON_DAYS if status == "expiring" else DEAD_STOCK_DEFAULT_DAYS
