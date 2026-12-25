"""How fast something sells, when to buy it again, and how much.

There were three answers to this: the page "To buy" (then "Buy again") waited until ten were
left, Nova divided ninety days by ninety, and the forecast page went by thirty.
This is the only one now. ``lib/services/demand.dart`` is the same thing on the
phone, and ``demand_cases.json`` holds examples that both must get right.

How it was chosen: a year was played through for hundreds of made-up products,
with festivals, new items, dying ones, late suppliers and empty shelves
(docs/superpowers/specs/2026-12-25-ai-rebuild-design.md). Waiting for ten lost
33 of every 100 sales, ninety days by ninety lost 5, and this loses under 2.

1. **Recent days count more.** A sale a month ago has half the say of one
   yesterday. When the last days run well ahead of that, half of it is believed.
2. **A day with an empty shelf says nothing** about how much people want.
3. **Buy when what is left might not last** until the supplier comes: enough
   for 97 of 100 such stretches, going by how much the sales jump about.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import List, Mapping, Optional, Sequence, Tuple

LOOK_BACK_DAYS = 120
HALF_LIFE_DAYS = 30.0
QUICK_HALF_LIFE_DAYS = 5.0
# A supplier whose delivery time nobody wrote down. Too low costs far more than
# too high: an empty shelf loses the sale, an early order only waits.
UNKNOWN_LEAD_DAYS = 5
COVER_DAYS = 10
# Every product starts with this limit, so it says nothing about what the owner wants.
UNTOUCHED_LIMIT = 10
# Unsold for this long, it is not running out, whatever is left of it.
SETTLED_AFTER_DAYS = 21
# An order this many days overdue is not coming any more; somebody forgot to close
# it. Counted as on its way, it would keep a finished product off the list for good.
FORGOTTEN_ORDER_DAYS = 14

_Z = {0.97: 1.8808, 0.90: 1.2816}


@dataclass(frozen=True)
class Demand:
    per_day: float = 0.0
    spread: float = 0.0              # variance of a day's sales
    days_left: Optional[int] = None  # None: it does not sell, so it cannot run out
    buy_at: int = 0
    buy_now: bool = False
    quantity: int = 0


def _weighed(sold: Sequence[int], open_: Sequence[bool], half_life: float) -> Tuple[float, float]:
    """Average and variance of a day, the newest day first in both lists."""
    step = 0.5 ** (1.0 / half_life)
    weight, total, mean, square = 1.0, 0.0, 0.0, 0.0
    for units, had in zip(sold, open_):
        if had:
            total += weight
            mean += weight * units
            square += weight * units * units
        weight *= step
    if total <= 0:
        return 0.0, 0.0
    mean /= total
    return mean, max(0.0, square / total - mean * mean)


def enough_for(mean: float, variance: float, share: float) -> int:
    """The units that cover [share] of all stretches with this average.

    Shop sales are lumpy: many days with none, then five at once. A negative
    binomial has that shape; far from zero it is as good as a normal curve.
    """
    if mean <= 0:
        return 0
    variance = max(variance, mean * 1.0001)
    if mean > 60:
        return math.ceil(mean + _Z[share] * math.sqrt(variance) - 1e-9)
    p = mean / variance
    k = min(mean * mean / (variance - mean), 1e6)
    p = k / (k + mean) if k >= 1e6 else p
    chance = p ** k
    covered, units = chance, 0
    while covered < share and units < 400:
        units += 1
        chance *= (k + units - 1) / units * (1 - p)
        covered += chance
    return units


def judge(
    sold: Sequence[int],
    had_stock: Sequence[bool],
    available: int,
    *,
    lead_days: int = 0,
    limit: int = UNTOUCHED_LIMIT,
    usual_limit: int = UNTOUCHED_LIMIT,
    on_the_way: int = 0,
    pack: int = 1,
) -> Demand:
    """[sold] and [had_stock] are whole days the shop has known the product for,
    newest first, without today: half a day looks like a slow one. [usual_limit] is
    what the shop's settings give a new product."""
    days = min(len(sold), LOOK_BACK_DAYS)
    sold, had_stock = list(sold)[:days], list(had_stock)[:days]
    rate, spread = _weighed(sold, had_stock, HALF_LIFE_DAYS)
    quick, quick_spread = _weighed(sold, had_stock, QUICK_HALF_LIFE_DAYS)
    if rate > 0 and quick > rate:
        rate, spread = (rate + quick) / 2, max(spread, quick_spread)
    spread = max(spread, rate)

    chosen = limit > 0 and limit not in (UNTOUCHED_LIMIT, usual_limit)
    coming = max(0, available) + max(0, on_the_way)
    if rate <= 0:
        # Nothing to go by. A limit the owner set is what they want; the one it
        # came with only speaks for a product that has not had time to sell. And a
        # limit of none asks for nothing.
        speaks = chosen or limit > 0 and days < SETTLED_AFTER_DAYS
        buy = speaks and coming <= limit
        return Demand(
            days_left=0 if available <= 0 else None,
            buy_at=limit if speaks else 0,
            buy_now=buy,
            quantity=_whole_packs(max(1, limit * 2 - coming), pack) if buy else 0,
        )

    wait = (lead_days if lead_days > 0 else UNKNOWN_LEAD_DAYS) + 1
    buy_at = enough_for(rate * wait, spread * wait, 0.97)
    if chosen:
        buy_at = max(buy_at, limit)
    buy = coming <= buy_at
    quantity = 0
    if buy:
        until = wait + COVER_DAYS
        target = max(enough_for(rate * until, spread * until, 0.90), buy_at + 1)
        quantity = _whole_packs(max(1, target - coming), pack)
    return Demand(
        per_day=rate,
        spread=spread,
        days_left=0 if available <= 0 else int(available / rate + 1e-9),
        buy_at=buy_at,
        buy_now=buy,
        quantity=quantity,
    )


def _whole_packs(units: int, pack: int) -> int:
    return units if pack <= 1 else -(-units // pack) * pack


def days_of(
    moves: Mapping[int, Tuple[int, int]], on_hand: int, days_known: int
) -> Tuple[List[int], List[bool]]:
    """Sales per day, and whether there was anything to sell.

    [moves] is {days ago: (sold, change in stock)}. The stock of each evening is
    worked out backwards from what is there now.
    """
    sold: List[int] = []
    had: List[bool] = []
    # Tonight's stock, taken back over today's moves, is last night's.
    evening = on_hand - moves.get(0, (0, 0))[1]
    for ago in range(1, min(days_known, LOOK_BACK_DAYS) + 1):
        units, change = moves.get(ago, (0, 0))
        morning = evening - change
        sold.append(units)
        had.append(units > 0 or morning > 0 or evening > 0)
        evening = morning
    return sold, had
