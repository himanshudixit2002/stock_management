"""Words that mean the same thing, brought down to one.

"Finished", "khatam", "over", "nil" and "नहीं बचा" are one idea to a shopkeeper.
Matching on ideas instead of words is what lets "maal neeche aa gaya" find "low
stock" with no network and no model, in well under a millisecond.

It is the weaker of the two ways ``understanding.py`` compares sentences. The
other one, embeddings, knows far more ways of saying things and needs Google.
This one is always there.
"""

from __future__ import annotations

import math
import re
from collections import Counter
from functools import lru_cache
from typing import Dict, FrozenSet, List, Sequence, Tuple

import hearing

# One idea a line: its name, then words for it as they are typed. Hindi script is
# written in Latin letters first, so it needs no lines of its own.
_IDEAS = """
gone      finished finish over khatam khatm nil zero khali empty gone sold-out nothing none bilkul available-not
soon      soon jaldi nearly almost about-to hone hone-wala wala-hai coming next agle aane going-to approaching ending ends
low       low less kam thoda thodi little few short shortage shortfall kami ghat ghata ghati ghatna neeche down reduced limited hardly scarce
fill      refill fill bharna bhar bharwana top-up restock replenish
buy       buy purchase order mangwana mangwa manga mangau mangao lana lao kharidna kharidu lena-hai shopping bring procure get-from likhwana stock-up
market    market wholesaler distributor supplier bazaar bazar mandi company
sell      sell sells selling sale sales bikta bikti bik bika bikri bikna bech bechta demand popular chalta chalti chal moving moves famous fast tez nikalta nikal running
like      like likes pasand favourite favorite want maang maangta ask pick
people    customer customers people log logon grahak public everyone party client buyer
most      most sabse best top highest zyada jyada more maximum number-one biggest max heavy
least     least lowest worst minimum smallest slowest slow dheere
not       not no nahi nahin nai mat never without nobody koi-nahi isn don doesn didn hasn haven won
lying     lying pada padi pade rakha sitting stuck dust purana old unsold dead mahino months bekaar useless atka phasa sad
extra     extra excess surplus faltu overstock too-much zaroorat-se-zyada fazool
worth     worth value keemat kimat valuation total-price cost-of-all
money     money paisa paise rupaye rupees rupee cash amount rakam payment payments funds
owe       owe owes owed due dues udhaar udhar baki baaki bakaya pending unpaid debt credit khata hisaab outstanding collect lena wapas lautaya loan
give      give gave given dena dene de deta dega diya diye pay paid pays chukana
profit    profit margin munafa fayda faida kamai kamata kamaya earn earning earnings gain bachta bachat income labh
loss      loss ghata-hua nuksaan nuksan lose losing below-cost
price     price rate daam dam bhav bhaav mrp charge kitne-ka kitne-mein costly
costly    expensive costliest pricey mehnga mehngi mahanga
cheap     cheap cheapest cheaper sasta sasti saste
when      when kab till how-long din days day tak last lasts chalega chalegi
where     where kahan kaha kidhar place jagah shelf location rack godown spot kept
who       who whose whom kaun kon kis kisne kiska kiske kisko kisse kin
count     how-many number count kitne kitna kitni total kul
expire    expire expired expiry expiring date spoil spoiled kharab sad-jayega rotten best-before
grow      grow increase badhana badhaun badhaye badhe improve better bigger more-money advice salah tips suggest idea ideas help
business  business dhandha dhanda shop dukaan dukan store karobar
report    report summary status haal condition overall overview short
all       all everything sab saara saare sara poora poori pura list complete every
kind      kind kinds type types category categories variety prakar tarah
come      come came aaya aaye aayi aa received receive arrived delivery delivered mila mile got pahunch
went      went gaya gaye gayi nikaal nikal-gaye remove out took taken le-gaya
broke     broke broken damaged damage toot tut phat kharab-ho waste
place     put add rakh rakho daal dal jod likh
remind    remind reminder yaad message bolo tell call phone
change    change set karo kar make now ab naya new
spend     spent spend kharch kharcha expense bill kiraya salary wages petrol diesel
if        if agar should whether kya-hoga chahiye theek good-idea
how       how kaise kese way tareeka
"""
_PHRASES: List[Tuple[re.Pattern, str]] = []
_WORDS: Dict[str, str] = {}
for _line in _IDEAS.strip().splitlines():
    _idea, *_said = _line.split()
    for _word in _said:
        if "-" in _word:
            _PHRASES.append((re.compile(rf"\b{_word.replace('-', ' ')}\b"), f"~{_idea}"))
        else:
            _WORDS.setdefault(_word, _idea)

# Said in every kind of question, so telling nothing about which one this is.
_EMPTY = frozenset(
    "a an the is are am was were be been do does did i me my mine we us our you your it its of to for in on at by with from "
    "and or so that this these those there here has have had can could will would shall may please kindly just also only "
    "which what kya kaunsa kaunsi kaunse konsa konsi ka ki ke ko se mein me par pe hai hain ho hota tha the thi hi bhi na "
    "mera meri mere mujhe hamara apna apne main maine hoon hun raha rahi rahe wala wali wale jo woh yeh ye vo ek "
    "show dikhao batao bata give tell check see find item items product products thing things goods saman samaan saamaan maal "
    "cheez cheezein stock piece pieces packet packets units nova bhai ji right today aaj".split()
)


@lru_cache(maxsize=8192)
def ideas(text: str) -> Tuple[str, ...]:
    """[text] as the ideas in it, and any other telling word as it sounds."""
    line = " ".join(re.findall(r"[a-z0-9{}]+", hearing.latin(text or "").lower()))
    found: List[str] = []
    for pattern, idea in _PHRASES:
        line, times = pattern.subn(" ", line)
        found += [idea] * min(times, 1)
    for word in line.split():
        idea = _WORDS.get(word) or _WORDS.get(word.rstrip("s"))
        if idea:
            found.append(f"~{idea}")
        elif word not in _EMPTY:
            found.append(word if word.startswith("{") or word.isdigit() else hearing.sound(word))
    return tuple(found)


def _near(a: str, b: str) -> bool:
    """One slip of the finger, in a word long enough for it to be one."""
    return a == b or (len(a) > 4 and len(b) > 4 and a[0] == b[0] and hearing.alike(a, b) >= 0.9)


class Shelf:
    """Example sentences, ready to be compared by the ideas they hold."""

    def __init__(self, examples: Sequence[str]):
        self._bags = [Counter(ideas(e)) for e in examples]
        seen: Counter = Counter()
        for bag in self._bags:
            seen.update(set(bag))
        total = len(self._bags) or 1
        self._weight = {idea: math.log(1 + total / n) for idea, n in seen.items()}
        self._rare = math.log(1 + total)
        self._size = [self._length(bag) for bag in self._bags]

    def _length(self, bag: Counter) -> float:
        return math.sqrt(sum((self._weight.get(i, self._rare)) ** 2 for i in bag)) or 1.0

    def scores(self, text: str) -> List[float]:
        """How much of what [text] says each example says too, 0 to 1."""
        bag = Counter(ideas(text))
        size = self._length(bag)
        out = []
        for other, other_size in zip(self._bags, self._size):
            shared = sum(self._weight.get(i, self._rare) ** 2 for i in bag if i in other)
            out.append(shared / (size * other_size))
        return out


def words_known(text: str) -> FrozenSet[str]:
    return frozenset(i for i in ideas(text) if i.startswith("~"))
