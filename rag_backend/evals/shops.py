"""Shops that are nothing like a kirana, for finding a product by its name.

A live bookshop showed what a shop of Maggi and Colgate never could: titles made
of everyday words ("The Power", "One of Us Is Lying"), the same product listed
twice, and long names with brackets and volumes. These have the same shapes and
none of anybody's data.

Every product is asked for by its full name, by the short name people use, by
its first words and with a slip of the finger; and the questions of ``meaning.py``
that name no product must not find one.

    venv/bin/python -m evals.shops            # all of them
    venv/bin/python -m evals.shops books -f   # one, with what went wrong
"""

from __future__ import annotations

import asyncio
import os
import re
import sys
from typing import Any, Dict, List, Tuple

os.environ["OFFLINE_MODE"] = "1"

BOOKS = """
The Power|Gone Girl|One of Us Is Lying|None of This Is True|The Midnight Library|It Ends with Us|Rich Dad Poor Dad
Thinking, Fast and Slow|The Girl with the Dragon Tattoo|The Hard Thing About Hard Things|Can't Hurt Me (Paperback)
A People's History of the World|The Subtle Art of Not Caring: Vol. 14|Spare|Becoming|Educated (Hardcover)|Atomic Habits
Atomic Habits - Copy 1|Atomic Habits - Copy 2|Daring Greatly - Copy 1|Daring Greatly - Copy 2|The Hunger Games
The Couple Next Door|All Systems Red|Demon Slayer Vol. 1 (Movie Tie-in Edition) - Copy 1|Demon Slayer Vol. 1|Demon Slayer Vol. 2|Demon Slayer Vol. 3|Hamnet|Annihilation
Astrophysics for People in a Hurry|Brief Answers to the Big Questions|The Last Thing He Told Me|Where the Crawdads Sing
The Splendid and the Vile (Deluxe Edition) - Copy 1|Structure and Interpretation of Computer Programs|Cosmos|Sapiens
The Lean Startup|Zero to One|Good to Great|Start with Why|What If|Keep Going|Dot Grid Journal|Tomorrow, and Tomorrow, and Tomorrow - Copy 1|The Fault in Our Stars - Copy 1|When Breath Becomes Air|The Best of Me|Money Talks|Adjustable Book Light
Lamy Safari Fountain Pen - Medium Nib|Lamy Safari Fountain Pen - Medium Nib (Sage)|Lamy Safari Fountain Pen - Medium Nib (Black)
"""
GIFTS = """
Elegant Board Game|Elegant Board Game|Elegant Yo-Yo|Elegant Yo-Yo|Elegant Candle|Rustic Wallet|Rustic Wallet|Rustic Yo-Yo
Rustic Desk Organizer|Rustic Tea Cup Set|Rustic Tea Cup Set|Colorful Watch|Colorful Watch|Colorful Pendant|Colorful Wall Art
Colorful Anniversary Card|Personalized Pop-up Card|Personalized Calligraphy Set|Personalized Bracelet|Personalized Vase
Personalized Picture Frame|Personalized Picture Frame|Classic Travel Mug|Classic Photo Mug|Classic Coffee Mug 350ml
Handmade Birthday Card|Handmade Greeting Card|Handmade Soap|Vintage Key Ring|Vintage Puzzle|Funny T-Shirt|Funny Socks
"""
MEDICINES = """
Dolo 650 Tablet|Crocin 500 Tablet|Crocin Advance Tablet|Pan 40 Tablet|Pan D Capsule|Azithral 500 Tablet|Azithral 250 Tablet
Combiflam Tablet|Volini Gel 30g|Volini Spray 40g|Vicks Vaporub 25ml|Digene Gel Mint 200ml|Digene Tablet Orange|ORS Powder Lemon
Benadryl Cough Syrup 100ml|Ascoril LS Syrup 100ml|Betadine Ointment 20g|Savlon Liquid 200ml|Hansaplast Bandage|Limcee 500 Tablet
Shelcal 500 Tablet|Becosules Capsule|Cetrizine 10 Tablet|Allegra 120 Tablet|Glucon D Orange 500g|Thermometer Digital
"""
CLOTHES = """
Blue Cotton Shirt M|Blue Cotton Shirt L|Blue Cotton Shirt XL|White Cotton Shirt M|White Cotton Shirt L|Black Denim Jeans 32
Black Denim Jeans 34|Blue Denim Jeans 32|Red Silk Saree|Green Silk Saree|Red Cotton Kurti M|Red Cotton Kurti L|Kids Frock Pink
Kids T-Shirt Yellow|Woolen Sweater Grey|Leather Belt Brown|Leather Wallet Black|Sports Socks White|School Uniform Shirt 28
"""
HARDWARE = """
PVC Pipe 1 Inch|PVC Pipe 2 Inch|PVC Elbow 1 Inch|LED Bulb 9W|LED Bulb 12W|LED Tube Light 20W|Anchor Switch 6A|Anchor Socket 16A
Asian Paints White 1L|Asian Paints White 4L|Asian Paints Primer 1L|Fevicol SH 1kg|Fevicol SH 500g|M Seal 100g|Steel Hammer
Screw Driver Set|Wood Screw 2 Inch|Copper Wire 1.5 sqmm|Copper Wire 2.5 sqmm|Door Lock Brass|Hacksaw Blade|Measuring Tape 5m
"""
MOBILES = """
Type C Cable 1m|Type C Cable 2m|Lightning Cable|Boat Earphones Bassheads|Boat Rockerz 255|Power Bank 10000mAh|Power Bank 20000mAh
Tempered Glass iPhone 13|Tempered Glass iPhone 14|Tempered Glass Redmi Note 12|Back Cover Samsung A14|Back Cover Redmi Note 12
Travel Charger 20W|Travel Charger 33W|Car Charger|Memory Card 32GB|Memory Card 64GB|Bluetooth Speaker|Neckband Blue|Selfie Stick
"""
SHOPS: Dict[str, Tuple[str, str]] = {
    "books": (BOOKS, "Books"), "gifts": (GIFTS, "Gifts"), "medicines": (MEDICINES, "Medicines"),
    "clothes": (CLOTHES, "Clothes"), "hardware": (HARDWARE, "Hardware"), "mobiles": (MOBILES, "Accessories"),
}
ASKS = ("how many {} do i have", "{} kitna hai", "price of {}", "add 5 {}", "where is {}")


def goods(shop: str) -> List[str]:
    return [n.strip() for n in SHOPS[shop][0].replace("\n", "|").split("|") if n.strip()]


def seed(shop: str) -> Any:
    from testkit import seed as put

    category = SHOPS[shop][1]
    return put(
        [
            {
                "id": f"{shop}-{i}", "barcode": f"8800{list(SHOPS).index(shop)}{i:05d}", "name": name, "category": category,
                "stock": 7 + (i * 13) % 60, "min_threshold": 10, "cost_price": 40 + (i * 7) % 90, "selling_price": 70 + (i * 11) % 160,
                "location": ("Front", "Back Room")[i % 2],
            }
            for i, name in enumerate(goods(shop))
        ],
        company_id=f"shop-{shop}",
    )


def core(name: str) -> str:
    """What people call it: no bracket, no "Copy 1", no subtitle."""
    return re.sub(r"\s*(?:\(.*?\)|:.*$| - copy \d+$)", "", name, flags=re.IGNORECASE).strip()


def forms(name: str) -> Dict[str, str]:
    said = core(name).lower()
    out = {"full": name, "short": said}
    parts = said.split()
    if len(parts) >= 4:
        out["start"] = " ".join(parts[:3])
    # A letter missed in the longest word, as thumbs do.
    longest = max(parts, key=len)
    if len(longest) >= 6 and longest.isalpha():
        at = len(longest) // 2
        out["slip"] = said.replace(longest, longest[:at] + longest[at + 1 :])
    return out


async def ask(facts: Any, company: str, question: str, session: str) -> Dict[str, Any]:
    from graph import rag_pipeline

    return await rag_pipeline.ainvoke({
        "question": question, "alternatives": [], "retries": 0, "history": [], "company_id": company,
        "business_type": "retail_store", "session_id": session, "facts": facts, "permissions": {"*"}, "client_actions": True,
    })


def found(facts: Any, state: Dict[str, Any], name: str, said: str) -> str:
    """right | asked (which of these, with it) | lost (asked, without it) | wrong"""
    import naming
    import persona

    text = state.get("generation") or ""
    options = " ".join(str(o.get("name")) for o in state.get("clarification_options") or [] if isinstance(o, dict))
    card = str(state.get("pending_action") or "")
    names = {name, persona._names(facts).get(name, name)}
    # The one called exactly what was said is right, whatever else begins like it.
    called = naming.core(said)
    names |= {n for p in facts.products if naming.core(p.name) == called for n in (p.name, persona._names(facts).get(p.name, p.name))}
    if len(called) >= 3:
        names |= {p.name for p in facts.products if naming.core(p.name)[: len(called)] == called and naming.core(name)[: len(called)] == called}
    here = any(n in text or n in card or n in options for n in names)
    asking = state.get("response_kind") == "clarification" or bool(options)
    if here:
        return "asked" if asking else "right"
    # Asked about by a word or two, several things are a fair answer when they
    # all have those words: "Atomic Habits" and its two copies.
    return "lost" if asking else "wrong"


async def names(facts: Any, company: str, products: List[str]) -> List[Tuple[str, str, str, str]]:
    out = []
    for i, name in enumerate(products):
        for kind, said in forms(name).items():
            question = ASKS[(i + len(kind)) % len(ASKS)].format(said)
            state = await ask(facts, company, question, f"{company}-{i}-{kind}")
            out.append((kind, found(facts, state, name, said), question, " ".join((state.get("generation") or "").split())[:140]))
    return out


async def questions(facts: Any, company: str, cases: List[Any]) -> List[Tuple[str, bool, str, str]]:
    """Whether a question about the whole shop is taken for one."""
    import understanding

    out = []
    for i, case in enumerate(cases):
        meaning = understanding.meanings().get(case.group)
        if meaning is None or meaning.kind != "ask" or meaning.needs:
            continue
        state = await ask(facts, company, case.turns[0], f"{company}-q{i}")
        plain = await ask(facts, company, meaning.say, f"{company}-p{case.group}")
        taken = (state.get("understood") or {}).get("meaning")
        same = (
            taken == case.group or bool(taken) and understanding._related(taken, case.group)
            or {taken, case.group} <= {"low", "buy", "soon"}
            or state.get("response_kind") != "clarification" and bool(set(_gist(state)) & set(_gist(plain)))
        )
        out.append((case.group, same, case.turns[0], " ".join((state.get("generation") or "").split())[:140]))
    return out


def _gist(state: Dict[str, Any]) -> List[str]:
    return re.findall(r"\*\*([^*]+)\*\*", (state.get("generation") or "").split("\n\n")[0])[:4]


def main() -> int:
    import contextlib
    import io

    import embedder
    from evals import meaning, recorded

    wanted = [a for a in sys.argv[1:] if a in SHOPS] or list(SHOPS)
    for shop in wanted:
        with contextlib.redirect_stdout(io.StringIO()):
            embedder.set_embedder(None if "-local" in sys.argv else recorded.Recorded())
            facts = seed(shop)
            by_name = asyncio.run(names(facts, f"shop-{shop}", list(dict.fromkeys(goods(shop)))))
            whole = asyncio.run(questions(facts, f"shop-{shop}", [*meaning.STRANGERS, *meaning.LOCKED]))
        good = sum(r[1] in {"right", "asked"} for r in by_name)
        fine = sum(r[1] for r in whole)
        print(f"{shop:10} names {good}/{len(by_name)} ({good / len(by_name):.0%})   whole shop {fine}/{len(whole)} ({fine / len(whole):.0%})")
        if "-f" in sys.argv:
            for kind, got, question, said in by_name:
                if got in {"lost", "wrong"}:
                    print(f"  {got} [{kind}] {question}\n      {said}")
            for group, same, question, said in whole:
                if not same:
                    print(f"  x [{group}] {question}\n      {said}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
