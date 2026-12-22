"""Thousands of mispronounced product names, across very different shops.

``evals/kirana.py`` is what one person thought to write down. This is a machine
mangling every name the way accents and recognisers do, then asking for it. Two
numbers matter, and the second matters more:

* **found**: the right product, or a short list with it on
* **wrong**: a different product, offered with confidence

    venv/bin/python -m evals.accents
"""

from __future__ import annotations

import os
import random
import re
import time
from types import SimpleNamespace
from typing import Dict, List, Tuple

os.environ["OFFLINE_MODE"] = "1"

SHOPS: Dict[str, List[str]] = {
    "kirana": """Maggi 2-Minute Noodles 70g|Parle-G Biscuit 800g|Britannia Good Day Cashew|Aashirvaad Atta 5kg|India Gate Basmati Rice 5kg
Toor Dal 1kg|Moong Dal 1kg|Chana Dal 1kg|Sugar 1kg|Tata Salt 1kg|Fortune Sunflower Oil 1L|Saffola Gold Oil 1L|Amul Ghee 500ml|Amul Milk 1L|Amul Butter 500g
Mother Dairy Curd 400g|Red Label Tea 500g|Taj Mahal Tea 250g|Nescafe Classic Coffee 50g|Thums Up 750ml|Sprite 750ml|Bisleri Water 1L|Surf Excel Detergent 1kg
Ariel Matic 1kg|Vim Bar 200g|Colgate Strong Teeth 200g|Dettol Soap 125g|Lifebuoy Soap 100g|Clinic Plus Shampoo 175ml|Lays Magic Masala|Kurkure Masala Munch
Haldiram Aloo Bhujia 200g|Cycle Agarbatti|Everest Garam Masala 100g|MDH Chana Masala 100g|Patanjali Honey 250g|Kissan Mixed Fruit Jam 500g|Good Knight Refill""",
    "mobile": """Samsung Galaxy A15 128GB|Redmi Note 13 Pro|Realme Narzo 60|Vivo Y28|Oppo A78|OnePlus Nord CE4|Boat Airdopes 141|Boat Rockerz 255|Noise ColorFit Pulse
Mi Power Bank 10000mAh|Ambrane Type C Cable|Portronics Car Charger|Tempered Glass iPhone 13|Silicone Cover Redmi Note 13|JBL Go 3 Speaker|SanDisk Memory Card 64GB
Zebronics Wired Mouse|Logitech Keyboard K120|Syska LED Bulb 9W|Duracell AA Battery""",
    "medical": """Crocin Advance 500mg|Dolo 650|Combiflam Tablet|Digene Gel Mint|Eno Lemon Sachet|Vicks VapoRub 50ml|Moov Spray 80g|Volini Gel 30g|Betadine Ointment 20g
Dettol Antiseptic Liquid 250ml|Band Aid Strips|Azithral 500|Pan 40 Tablet|Shelcal 500|Becosules Capsule|Cetzine Tablet|Himalaya Liv 52|Dabur Chyawanprash 500g
Revital H Capsule|Accu Chek Test Strips|Hansaplast Cotton Roll|Horlicks Classic Malt 500g""",
    "clothing": """Raymond Formal Shirt White 40|Peter England Trouser Black 34|Levis Slim Jeans Blue 32|Cotton Kurta Red L|Banarasi Silk Saree Maroon|Chikankari Kurti Pink M
Jockey Vest White 95|Lux Cozi Brief 90|Anarkali Suit Green XL|Rupa Thermal Set M|Pashmina Shawl Beige|Khadi Nehru Jacket Navy|Leggings Black Free Size|Dupatta Phulkari Yellow""",
    "hardware": """Asian Paints Apex White 20L|Berger Weathercoat 10L|Fevicol SH 1kg|Pidilite M Seal|Ultratech Cement 50kg|Havells MCB 32A|Anchor Switch 6A|Finolex Wire 1.5mm
Supreme PVC Pipe 1 inch|Hindware Tap Chrome|Stanley Hammer 16oz|Taparia Screwdriver Set|Godrej Lock 7 Lever|Philips Tube Light 20W|Birla White Putty 40kg|Sandpaper 120 Grit""",
}
CATALOG = {shop: [n.strip() for n in re.split(r"[|\n]", names) if n.strip()] for shop, names in SHOPS.items()}

# Things people do ask for, that none of the shop's names are.
ELSEWHERE = {
    "kirana": "pepsi mirinda nutella kellogs oreo pampers sensodyne harpic odonil bournvita complan maaza frooti limca kinder ferrero yakult pringles ketchup vinegar",
    "mobile": "nokia motorola playstation xbox garmin gopro kindle macbook lenovo printer projector router webcam tripod hisense",
    "medical": "disprin saridon burnol strepsils otrivin gelusil allegra montair ecosprin thermometer nebulizer glucon",
    "clothing": "blazer tuxedo lehenga sherwani swimsuit gloves necktie muffler raincoat socks pyjama handkerchief",
    "hardware": "drill grinder ladder bucket shovel wheelbarrow plywood hinges varnish turpentine generator",
}

_SWAPS: Tuple[Tuple[str, str], ...] = (
    ("v", "w"), ("w", "v"), ("z", "j"), ("sh", "s"), ("s", "sh"), ("ph", "f"), ("f", "ph"), ("ee", "i"), ("i", "ee"), ("oo", "u"),
    ("u", "oo"), ("a", "e"), ("e", "a"), ("e", "i"), ("o", "a"), ("ai", "e"), ("th", "t"), ("t", "th"), ("d", "dh"), ("c", "k"),
    ("k", "c"), ("x", "ks"), ("ck", "k"), ("y", "ee"), ("er", "ar"), ("ar", "er"), ("on", "an"), ("ll", "l"), ("tt", "t"), ("mm", "m"),
    ("g", "gg"), ("l", "ll"), ("r", "rr"), ("a", "aa"), ("ou", "au"), ("j", "g"), ("bh", "b"), ("dh", "d"),
)


def mangle(name: str, rng: random.Random, strength: int) -> str:
    """[name] as an accent and a recogniser between them might write it."""
    said = [w for w in re.findall(r"[a-z]+|\d+[a-z]*", name.lower()) if not w[0].isdigit()][: rng.choice((1, 2, 2, 3))]
    for _ in range(strength):
        at = rng.randrange(len(said))
        word = said[at]
        fits = [(a, b) for a, b in _SWAPS if a in word[1:] or (a in word and a in "vwzsfk")]
        if fits and len(word) > 2:
            a, b = rng.choice(fits)
            spots = [m.start() for m in re.finditer(a, word)]
            spot = rng.choice(spots)
            said[at] = word[:spot] + b + word[spot + len(a) :]
    if rng.random() < 0.12:
        at = rng.randrange(len(said))
        if len(said[at]) >= 7:
            cut = len(said[at]) // 2
            said[at : at + 1] = [said[at][:cut], said[at][cut:]]
    return " ".join(said)


def _facts(names: List[str]):
    from facts import ProductFact

    products = [ProductFact(id=f"p{i}", barcode=f"X{i:05d}", name=n, quantity=10) for i, n in enumerate(names)]
    facts = SimpleNamespace(
        products=products, categories=[], known_locations=[], supplier_names=[], batches=[], customers=[], invoices=[],
        by_id=lambda pid, by={p.id: p for p in products}: by.get(pid),
    )
    return facts


FRAMES = ("{} kitna hai", "how many {} do i have", "add 20 {}", "{} ka price batao", "{} 10 packet order karo", "{} khatam ho gaya kya")


def trial(shop: str, strength: int, rounds: int = 6, seed: int = 7) -> Dict[str, float]:
    import hearing

    rng = random.Random(f"{shop}{strength}{seed}")
    facts = _facts(CATALOG[shop])
    tally = {"found": 0, "asked": 0, "missed": 0, "wrong": 0}
    misses, wrongs = [], []
    for p in facts.products:
        for _ in range(rounds):
            said = mangle(p.name, rng, strength)
            heard = hearing.listen(rng.choice(FRAMES).format(said), facts)
            got = {q.id for n in heard.names for q in n.products}
            # What a customer would call it may truly fit two things on the shelf.
            if not got:
                tally["missed"] += 1
                misses.append((said, p.name))
            elif p.id not in got:
                plain = {q.id for q in facts.products if all(w in q.name.lower() for w in said.split())}
                tally["wrong"] += 0 if plain else 1
                tally["asked"] += 1 if plain else 0
                if not plain:
                    wrongs.append((said, p.name, [q.name for n in heard.names for q in n.products][:2]))
            elif len(got) > 1:
                tally["asked"] += 1
            else:
                tally["found"] += 1
    total = sum(tally.values())
    invented = [
        (w, [q.name for n in h.names for q in n.products][:2])
        for w in ELSEWHERE[shop].split()
        for h in [hearing.listen(f"add 20 {w}", facts)] if h.names
    ]
    return {k: v / total * 100 for k, v in tally.items()} | {
        "n": total, "invented": invented, "misses": misses, "wrongs": wrongs, "elsewhere": len(ELSEWHERE[shop].split()),
    }


def main(verbose: bool = True) -> None:
    print(f"{'shop':10} {'slips':>5} {'said':>5} {'found':>6} {'asked':>6} {'missed':>6} {'WRONG':>6}   not sold here, but guessed")
    for shop in CATALOG:
        for strength in (0, 1, 2, 3):
            r = trial(shop, strength)
            made_up = f"{len(r['invented'])}/{r['elsewhere']} {r['invented'][:3]}" if strength == 0 else ""
            print(f"{shop:10} {strength:5} {r['n']:5} {r['found']:5.0f}% {r['asked']:5.0f}% {r['missed']:5.0f}% {r['wrong']:5.1f}%   {made_up}")
            if verbose and strength == 2:
                print("      wrong:", r["wrongs"][:4])
                print("      missed:", r["misses"][:6])
    import hearing

    rng = random.Random(1)
    base = [n for names in CATALOG.values() for n in names]
    big = _facts([f"{rng.choice(base)} {rng.choice('ABCDEFGH')}{i}" for i in range(2500)])
    began = time.perf_counter()
    hearing.ear_for(big)
    built = time.perf_counter() - began
    times = []
    for _ in range(120):
        said = FRAMES[rng.randrange(6)].format(mangle(rng.choice(base), rng, 2))
        t = time.perf_counter()
        hearing.listen(said, big)
        times.append((time.perf_counter() - t) * 1000)
    times.sort()
    print(f"\n2,500 products: ready in {built * 1000:.0f}ms, then {times[60]:.1f}ms a sentence (slowest {times[-1]:.0f}ms)")


if __name__ == "__main__":
    main()
