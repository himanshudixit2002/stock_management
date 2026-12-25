#!/usr/bin/env python3
"""Writes demand_cases.json, which the phone and the server are both held to.

    venv/bin/python tools/build_demand_cases.py

Run it after changing ``demand.py`` on purpose, then make ``lib/services/demand.dart`` match.
"""

import json
import os
import random
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from demand import days_of, enough_for, judge  # noqa: E402

OUT = os.path.join(os.path.dirname(__file__), "..", "demand_cases.json")

# name: (moves {days ago: (sold, change)}, on hand, days known, held, on the way, lead, limit, pack[, the shop's usual limit])
NAMED = {
    "steady, ten a day, supplier in two days": ({d: (10, -10 if d % 7 else 60) for d in range(1, 60)}, 45, 60, 0, 0, 2, 10, 1),
    "steady and plenty left": ({d: (10, -10) for d in range(1, 60)}, 400, 60, 0, 0, 2, 10, 1),
    "limit of ten would be too late": ({d: (20, -20) for d in range(1, 90)}, 60, 90, 0, 0, 3, 10, 1),
    "one a week, ten left is plenty": ({d: (1, -1) for d in range(3, 90, 7)}, 10, 90, 0, 0, 2, 10, 1),
    "never sold, settled": ({}, 6, 90, 0, 0, 2, 10, 1),
    "never sold, new in the shop": ({}, 6, 5, 0, 0, 2, 10, 1),
    "never sold, the owner set a limit": ({}, 6, 90, 0, 0, 2, 8, 1),
    "sells slowly, the owner wants many": ({d: (1, -1) for d in range(3, 90, 7)}, 20, 90, 0, 0, 2, 25, 1),
    "empty for a month does not mean unwanted": ({**{30: (4, -4)}, **{d: (6, -6) for d in range(31, 60)}}, 0, 60, 0, 0, 3, 10, 1),
    "suddenly wanted": ({**{d: (12, -12) for d in range(1, 6)}, **{d: (2, -2) for d in range(6, 60)}}, 50, 60, 0, 0, 3, 10, 1),
    "wanted no more": ({d: (8, -8) for d in range(45, 100)}, 30, 100, 0, 0, 3, 10, 1),
    "some of it is promised": ({d: (3, -3) for d in range(1, 50)}, 40, 50, 25, 0, 2, 10, 1),
    "already on its way": ({d: (3, -3) for d in range(1, 50)}, 5, 50, 0, 60, 2, 10, 1),
    "comes in boxes of twelve": ({d: (3, -3) for d in range(1, 50)}, 8, 50, 0, 0, 2, 10, 12),
    "supplier's time not known": ({d: (4, -4) for d in range(1, 50)}, 30, 50, 0, 0, 0, 10, 1),
    "first day in the shop": ({0: (5, 15)}, 15, 0, 0, 0, 2, 10, 1),
    "sold a lot today": ({**{0: (40, -40)}, **{d: (5, -5) for d in range(1, 30)}}, 12, 30, 0, 0, 2, 10, 1),
    "three a day and three left is one day": ({d: (3, -3) for d in range(1, 50)}, 3, 50, 0, 0, 2, 10, 1),
    "a limit of none asks for nothing": ({}, 0, 5, 0, 0, 2, 0, 1),
    "a limit of none, and it sells": ({d: (2, -2) for d in range(1, 50)}, 3, 50, 0, 0, 2, 0, 1),
    "the limit every product of this shop begins with": ({}, 3, 90, 0, 0, 2, 5, 1, 5),
    "another limit than the shop's usual one": ({}, 3, 90, 0, 0, 2, 6, 1, 5),
}


def case(name, moves, on_hand, known, held, coming, lead, limit, pack, usual=10):
    sold, had = days_of(moves, on_hand, known)
    d = judge(sold, had, max(0, on_hand - held), lead_days=lead, limit=limit, usual_limit=usual, on_the_way=coming, pack=pack)
    return {
        "name": name,
        "moves": [[ago, units, change] for ago, (units, change) in sorted(moves.items())],
        "on_hand": on_hand, "days_known": known, "held": held, "on_the_way": coming,
        "lead_days": lead, "limit": limit, "usual_limit": usual, "pack": pack,
        "want": {"per_day": round(d.per_day, 6), "days_left": d.days_left, "buy_at": d.buy_at, "buy_now": d.buy_now, "quantity": d.quantity},
    }


def main() -> int:
    r = random.Random(25122026)
    rows = [case(name, *given) for name, given in NAMED.items()]
    for n in range(40):
        known = r.choice([3, 12, 25, 60, 150])
        fast = r.choice([0.1, 0.6, 2, 9, 35])
        moves = {}
        for ago in range(0, known + 1):
            units = sum(r.random() < 0.5 for _ in range(int(fast * 2))) if fast >= 1 else int(r.random() < fast)
            bought = r.choice([0, 0, 0, 0, 0, int(fast * 6) + 1])
            if units or bought:
                moves[ago] = (units, bought - units)
        rows.append(case(
            f"any shop {n + 1}", moves, r.choice([0, 1, 4, 15, 60, 300]), known, r.choice([0, 0, 0, 3]),
            r.choice([0, 0, 0, 20]), r.choice([0, 1, 2, 3, 7, 14]), r.choice([10, 10, 10, 5, 30]), r.choice([1, 1, 1, 6, 24]),
        ))
    enough = [[m, v, s, enough_for(m, v, s)] for m, v in ((0.3, 0.4), (2, 2), (5, 14), (30, 90), (59.9, 200), (61, 300), (400, 900)) for s in (0.90, 0.97)]
    with open(OUT, "w", encoding="utf-8") as out:
        lines = ",\n".join(json.dumps(row, ensure_ascii=False) for row in rows)
        out.write(f'{{"enough_for": {json.dumps(enough)},\n"cases": [\n{lines}\n]}}\n')
    print(f"{len(rows)} cases")
    return 0


if __name__ == "__main__":
    sys.exit(main())
