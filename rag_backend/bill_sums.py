"""Does a supplier's bill add up?

So many times the price, less the discount, is the amount of a row, and the rows
make the total. A model that copies a bill makes mistakes and cannot say where:
asked how sure it is, it makes up a number. These sums can say. What fits is
sure, what does not fit is marked, and where everything else fits, the one wrong
number can be worked out.

A row that fits itself is not enough. From a blurred photo a model reads 66.50
and 665.00 where the bill says 88.50 and 885.00, and once it even made up a "total
before GST" that was the sum of its own rows. The total at the end is the judge:
only when the rows come to it are they sure.

Bills are written in many ways: the discount in percent or in rupees, GST in the
amount or under it, the price for a box or for a piece. All of these are tried,
and the way that fits the most rows is how this bill is written.

Nothing here knows about products, shops or models.
"""

from __future__ import annotations

import itertools
import math
from dataclasses import dataclass, field
from typing import Iterator, List, NamedTuple, Optional, Sequence, Tuple

from bill_units import PACKS, pack_counts, unit_of

Money = Optional[float]


@dataclass
class Row:
    """One row of goods, as printed. None is "not on the bill", never zero."""

    name: str
    code: str = ""
    hsn: str = ""
    qty: Money = None
    # Pieces beside the full boxes: the 6 in "2 box 6 pcs".
    loose: Money = None
    free: float = 0.0
    unit: str = ""
    pack: str = ""
    mrp: Money = None
    rate: Money = None
    # The numbers in up to two discount columns. Percent or rupees: the sums tell.
    off: Tuple[Money, Money] = (None, None)
    gst: Money = None
    amount: Money = None
    batch: str = ""
    expiry: str = ""

    # --- what the sums found out ---
    # Its own sum is right: so many times the price is the amount.
    fits: bool = False
    # And something else says so too: the total of the bill, or a second reader.
    qty_sure: bool = False
    rate_sure: bool = False
    # How many pieces were charged for, when the row itself says so: its price is for one
    # piece though it counts boxes, or it has boxes and pieces.
    pieces: Money = None
    # That number came from the amount alone. The bill does not print how many are in a box.
    pieces_guessed: bool = False
    # A number the bill does not print, made from the other two: "qty", "rate" or "amount".
    made: str = ""
    # What its own numbers come to, when that is not the amount beside them.
    comes_to: Money = None
    # What the row cost. None when the bill does not say how much GST is in it.
    without_gst: Money = None
    with_gst: Money = None
    note: str = ""

    @property
    def is_free(self) -> bool:
        return self.amount == 0 or (self.rate == 0 and not self.amount)

    @property
    def packs(self) -> Tuple[int, ...]:
        """How many are in one box, as far as the row says it."""
        return pack_counts(self.pack, self.name)


@dataclass
class Bill:
    supplier: str = ""
    gstin: str = ""
    phone: str = ""
    number: str = ""
    date: str = ""
    rows: List[Row] = field(default_factory=list)
    taxable: Money = None
    discount: Money = None
    gst: Money = None
    # Freight, packing, cess: on the bill, but not in any row.
    other: Money = None
    total: Money = None
    # The bill says that GST is inside its prices.
    inclusive: Optional[bool] = None

    # --- what the sums found out ---
    # None when there is no total to check with.
    adds_up: Optional[bool] = None
    rows_total: float = 0.0
    # What the rows should come to, by the total.
    should_be: float = 0.0
    # What does not fit, for whoever reads the bill again. Not what would fit: then it is made to.
    trouble: List[str] = field(default_factory=list)
    # Two readers saw different things: the photo is too poor to go by.
    unclear: bool = False


# ---------------------------------------------------------------------------
# One row
# ---------------------------------------------------------------------------


class Way(NamedTuple):
    """How a bill writes its rows."""

    first: str   # its first discount: percent | rupees | shown (printed, but already taken off)
    second: str
    tax: str     # the amount is: plain (price times count) | with GST | half (with GST, but only CGST is printed) | taken (GST taken out)


_OFF = ("percent", "rupees", "shown")
_TAX = ("plain", "with", "half", "taken")


class Count(NamedTuple):
    """What the price may have been multiplied by."""

    times: float
    pieces: Money = None      # how many pieces that is, when it says so


def _counts(row: Row) -> Iterator[Count]:
    """The ways to count this row, the plainest first."""
    qty, loose = row.qty or 0.0, row.loose or 0.0
    if not loose:
        yield Count(qty)
    elif not qty:
        yield Count(loose, loose)
    for per in row.packs:
        pieces = qty * per + loose
        yield Count(pieces, pieces)
        if loose:
            yield Count(qty + loose / per, pieces)
    if loose and qty:
        # A column with all the pieces, not the ones beside the boxes.
        yield Count(loose, loose)


def _less(value: float, number: Money, how: str) -> float:
    if not number or how == "shown":
        return value
    return value * (1 - number / 100) if how == "percent" else value - number


def _factor(gst: Money, tax: str) -> float:
    share = (gst or 0) / 100
    return {"plain": 1.0, "with": 1 + share, "half": 1 + 2 * share, "taken": 1 / (1 + share)}[tax]


def _amount(row: Row, times: float, way: Way) -> float:
    value = _less(_less(times * (row.rate or 0), row.off[0], way.first), row.off[1], way.second)
    return value * _factor(row.gst, way.tax)


def _slack(amount: float, times: float) -> float:
    """How far two amounts may be apart and still be the same.

    A price is printed to two places, so 240 of them can be a rupee off; a bill
    written by hand leaves out the paise; and a last figure misread, 20 paise in
    1,298, changes nothing.
    """
    whole = 0.5 if float(amount).is_integer() else 0.0
    return 0.012 + max(abs(amount) * 0.0005, min(0.005 * times + whole, max(1.0, abs(amount) * 0.01)))


def _fit(row: Row, way: Way, exactly: bool = False) -> Optional[Count]:
    """The count that makes this row right when it is written in this way."""
    amount = row.amount or 0.0
    for count in _counts(row):
        room = 0.012 + 0.005 * count.times if exactly else _slack(amount, count.times)
        if count.times > 0 and abs(_amount(row, count.times, way) - amount) <= room:
            return count
    return None


def _boxes_at_a_price_for_one(row: Row, way: Way) -> bool:
    """ "4 box" at 7.60 comes to 729.60: then 24 are in a box, though the bill does not say it."""
    if unit_of(row.unit) not in PACKS or not row.qty or row.loose or row.packs:
        return False
    box = _amount(row, row.qty, way)
    per = round((row.amount or 0) / box) if box > 0 else 0
    if not 2 <= per <= 1000 or abs(box * per - (row.amount or 0)) > min(_slack(row.amount or 0, row.qty * per), box * 0.05):
        return False
    row.pieces, row.pieces_guessed = row.qty * per, True
    return True


def _complete(row: Row) -> bool:
    return bool((row.qty or row.loose) and row.rate and row.amount)


def _way_of(rows: Sequence[Row]) -> Way:
    """The way of writing that fits the most rows; of those that fit equally many, the plainest."""
    full = [r for r in rows if _complete(r)]
    first = _OFF if any(r.off[0] for r in full) else _OFF[:1]
    second = _OFF if any(r.off[1] for r in full) else _OFF[:1]
    taxes = _TAX if any(r.gst for r in full) else _TAX[:1]
    ways = [Way(a, b, t) for t in taxes for a in first for b in second]
    return max(ways, key=lambda way: sum(_fit(r, way) is not None for r in full))


def _fits(row: Row, way: Way) -> bool:
    """Whether the row's own sum is right. Keeps what that says about the count."""
    count = _fit(row, way)
    if count is None and row.gst:
        # Copied from the column beside: this one amount has GST in it, or has not.
        for tax in _TAX:
            count = _fit(row, way._replace(tax=tax), exactly=True)
            if count:
                row.amount = (row.amount or 0) / _factor(row.gst, tax) * _factor(row.gst, way.tax)
                break
    if count is None:
        return _boxes_at_a_price_for_one(row, way)
    row.pieces = count.pieces
    return True


def _fill(row: Row, way: Way) -> None:
    """Makes the number the bill does not print from the other two."""
    if row.amount is None and row.rate and (row.qty or row.loose):
        count = next(_counts(row))
        row.amount, row.pieces, row.made = round(_amount(row, count.times, way), 2), count.pieces, "amount"
    elif row.rate is None and row.amount and row.qty:
        one = Row(name="", rate=1.0, off=row.off if way.first == way.second == "percent" else (None, None), gst=row.gst)
        whole = _amount(one, row.qty, way)
        if whole > 0:                            # nothing is left to divide by after "100% off"
            row.rate, row.made = round(row.amount / whole, 4), "rate"
    elif not row.qty and not row.loose and row.amount and row.rate:
        qty = row.amount / (_amount(row, 1.0, way) or 1)
        if qty >= 0.99 and abs(qty - round(qty)) < 0.01:
            row.qty, row.made = float(round(qty)), "qty"


# ---------------------------------------------------------------------------
# The rows and the total
# ---------------------------------------------------------------------------


class Reached(NamedTuple):
    """How the rows come to the total of the bill."""

    gst_inside: Optional[bool]     # None: there is no GST on this bill
    discount: float                # taken off below the rows, and so off what each of them cost
    apart: float


def _reach(bill: Bill, way: Way, amounts: Sequence[Tuple[Row, float]], as_read: bool = True) -> Optional[Reached]:
    """The way from these amounts to the total, if there is one."""
    rows = sum(amount for _, amount in amounts)
    # Each row is rounded to the paisa and the total to the rupee, by some sellers always down or up. That gets no
    # room on a small bill, where a rupee is much, nor for amounts that were worked out.
    slack = 0.01 * len(amounts) + (1.0 if as_read and (bill.total or 0) >= 500 else 0.51)
    if not bill.total:
        near = [Reached(False if bill.gst else None, off, abs(rows - off - bill.taxable)) for off in _maybe(bill.discount)] if bill.taxable else []
        return next((r for r in near if r.apart <= slack), None)

    known = all(row.gst is not None or not amount for row, amount in amounts)
    twice = 2 if way.tax == "half" else 1
    shares = [(amount, (row.gst or 0) * twice / 100) for row, amount in amounts]
    on_top = sum(amount * share for amount, share in shares) if known else 0.0
    inside = sum(amount * share / (1 + share) for amount, share in shares) if known else 0.0
    found: List[Reached] = []
    for other, off in itertools.product(_maybe(bill.other), _maybe(bill.discount)):
        left, share = rows - off + other, 1 - off / rows if rows else 1.0
        # GST in the amounts. If the bill prints how much, it has to be what the percents of the rows make it.
        if way.tax != "taken" and not (bill.gst and inside and way.tax == "plain" and abs(bill.gst - inside * share) > max(1.0, inside * 0.03)):
            found.append(Reached(True if bill.gst or inside else None, off, abs(left - bill.total)))
        # GST under them: as printed there, or as the percents of the rows make it.
        if way.tax in ("plain", "taken"):
            found += [Reached(False, off, abs(left + gst - bill.total)) for gst in (bill.gst or 0, on_top * share) if gst]
    return min((r for r in found if r.apart <= slack), key=lambda r: (r.discount > 0, r.apart), default=None)


def _maybe(value: Money) -> Tuple[float, ...]:
    return (0.0, value) if value else (0.0,)


def _settle(bill: Bill, way: Way, apart: List[Tuple[Row, float]]) -> Optional[Reached]:
    """Whether the rows come to the total. For rows whose own sum is wrong, it also
    chooses between the amount as read and what the row comes to: the total decides,
    and only when one choice alone reaches it.
    """
    wrong = {id(row): made for row, made in apart}
    if len(apart) > 8:
        return None
    answers = []
    for as_read in itertools.product((True, False), repeat=len(apart)):
        keep = dict(zip(wrong, as_read))
        reached = _reach(bill, way, [(r, (r.amount or 0) if keep.get(id(r), True) else wrong[id(r)]) for r in bill.rows], as_read=all(as_read))
        if reached:
            answers.append((as_read, reached))
    if not answers or (len(answers) > 1 and not all(answers[0][0])):
        return None
    as_read, reached = answers[0]
    for (row, made), keep_it in zip(apart, as_read):
        if not keep_it:
            row.amount, row.qty_sure, row.rate_sure = round(made, 2), True, True
            row.note = f"The amount was hard to read. {say(row.amount)} fits the total."
    return reached


def _without_repeats(bill: Bill, way: Way) -> Optional[Reached]:
    """Takes out rows that were copied twice, if the total is right then: two photos often share a few."""
    rows = bill.rows
    seen, again = set(), []
    for at, row in enumerate(rows):
        key = (row.name.lower(), row.qty, row.rate, row.amount)
        if key in seen:
            again.append(at)
        seen.add(key)
    for some in ([again] if len(again) > 1 else []) + [[at] for at in again]:
        kept = [row for at, row in enumerate(rows) if at not in some]
        reached = _reach(bill, way, [(r, r.amount or 0) for r in kept])
        if reached:
            bill.rows = kept
            return reached
    return None


def _digits(value: float) -> str:
    return f"{value:.2f}".rstrip("0").rstrip(".").replace(".", "")


def _misread(a: float, b: float) -> bool:
    """Whether [a] could have been read for [b]: one figure other, more or less, two swapped, or only the point."""
    x, y = sorted((_digits(a), _digits(b)), key=len)
    if len(y) > len(x):
        return any(y[:i] + y[i + 1:] == x for i in range(len(y)))
    differ = [i for i in range(len(x)) if x[i] != y[i]]
    swapped = len(differ) == 2 and differ[1] == differ[0] + 1 and x[differ[0]] + x[differ[1]] == y[differ[1]] + y[differ[0]]
    return len(differ) <= 1 or swapped


def _repair(row: Row, way: Way) -> bool:
    """The amount is right, and the row's own sum is not: is it clear which of the other two was misread?

    What comes out is the best there is to propose. Neither of the two is sure.
    """
    comes_to = _amount(row, row.qty or 0, way)
    if row.loose or comes_to <= 0 or not row.amount or not row.qty or not row.rate:
        return False
    paid_for = row.qty - row.free
    if row.free and paid_for > 0 and abs(_amount(row, paid_for, way) - row.amount) <= 0.02:
        row.qty = paid_for                        # "10+2" was copied as 12, and 2 free
        row.note = f"We took {say(paid_for)} as paid for, and {say(row.free)} as free. Please check."
        return True
    qty = float(round(row.qty * row.amount / comes_to))
    rate = round(row.rate * row.amount / comes_to, 2)
    in_rupees = any(number and how == "rupees" for number, how in zip(row.off, way))
    qty_fits = qty >= 1 and _misread(row.qty, qty) and abs(_amount(row, qty, way) - row.amount) <= _slack(row.amount, qty)
    rate_fits = rate > 0 and _misread(row.rate, rate) and not in_rupees
    if qty_fits == rate_fits:
        return False
    if qty_fits:
        row.qty = qty
    else:
        row.rate = rate
    row.note = f"We worked out {say(qty if qty_fits else rate)} from the amount. Please check."
    return True


def say(value: float) -> str:
    """A number as people write it: 7.60, 1,240 and 48."""
    return f"{value:,.0f}" if float(value).is_integer() else f"{value:,.2f}"


def check(bill: Bill) -> Bill:
    """Finds what is sure on [bill], works out what can be, and marks the rest. Changes it and gives it back."""
    way = _way_of(bill.rows)
    apart: List[Tuple[Row, float]] = []     # rows whose own sum is wrong, with what it comes to
    for row in bill.rows:
        if row.is_free:
            row.amount, row.fits = 0.0, True
        elif not _complete(row):
            _fill(row, way)
            row.fits = row.made == "amount"
        elif _fits(row, way):
            row.fits = True
        else:
            apart.append((row, _amount(row, next(_counts(row)).times, way)))

    reached = _settle(bill, way, apart)
    if not reached and not apart:
        reached = _without_repeats(bill, way)
    bill.rows_total = round(sum(r.amount or 0 for r in bill.rows), 2)
    bill.adds_up = bool(reached) if bill.total or bill.taxable else None
    if reached:
        for row in bill.rows:
            row.qty_sure = row.qty_sure or row.fits
            row.rate_sure = row.rate_sure or row.fits

    for row, comes_to in apart:
        if row.qty_sure or (reached and _repair(row, way)):
            continue
        row.comes_to = comes_to
        less = " less the discount" if any(row.off) else ""
        row.note = f"{say(next(_counts(row)).times)} x {say(row.rate or 0)}{less} is {say(round(comes_to, 2))}, but the bill says {say(row.amount or 0)}."
        bill.trouble.append(f"{row.name}: {row.note}")
    if bill.adds_up is False:
        bill.should_be = _wanted(bill, way)
        bill.trouble.append(f"The rows come to {say(bill.rows_total)}. That is not the total of the bill.")
    _cost(bill, way, reached)
    return bill


def _wanted(bill: Bill, way: Way) -> float:
    """What the rows should come to, going back from the total."""
    if not bill.total:
        return bill.taxable or 0.0
    under = 0.0 if way.tax in ("with", "half") else bill.gst or 0.0
    return round(bill.total - under - (bill.other or 0.0) + (bill.discount or 0.0), 2)


_GST_RATES = (0.25, 1.5, 3, 5, 18, 40)


def _cost(bill: Bill, way: Way, reached: Optional[Reached]) -> None:
    """What each row cost, with GST and without."""
    inside: Optional[bool] = {"with": True, "half": True, "taken": False}.get(way.tax)
    if inside is None:
        inside = reached.gst_inside if reached else None
        if inside is None and (bill.inclusive or bill.gst or any(r.gst for r in bill.rows)):
            inside = bool(bill.inclusive)
    # Taken off only when the total needs it: many bills print "you saved 120", which the rows already have in them.
    off = reached.discount if reached else 0.0
    left = 1 - off / bill.rows_total if bill.rows_total > off > 0 else 1.0
    # When the rows have no rate of their own there may be one for all of them. 16.7% is none: it is 5 and 18 together.
    shared: Money = None
    base = bill.rows_total - off - (bill.gst or 0 if inside else 0)
    if bill.gst and base > 0 and not any(r.gst for r in bill.rows):
        shared = next((rate for rate in _GST_RATES if abs(100 * bill.gst / base - rate) <= 0.1), None)

    for row in bill.rows:
        if way.tax == "half" and row.gst:
            row.gst *= 2
        if row.amount is None:
            continue
        # Where the two differ, the price in the row says better what one costs, unless it is far off.
        amount = row.comes_to if row.comes_to and row.amount and 0.5 <= row.comes_to / row.amount <= 2 else row.amount
        paid, rate = amount * left, row.gst if row.gst is not None else shared
        if inside is None:
            row.with_gst = row.without_gst = paid          # no GST anywhere on this bill
        elif inside:
            row.with_gst, row.without_gst = paid, None if rate is None else paid / (1 + rate / 100)
        else:
            row.without_gst, row.with_gst = paid, None if rate is None else paid * (1 + rate / 100)


# ---------------------------------------------------------------------------
# Two readings of one bill
# ---------------------------------------------------------------------------


def quality(bill: Bill) -> Tuple[bool, bool, float, int]:
    """For telling the better of two readings: the one that adds up, and then the one with less to check."""
    fit = sum(r.fits for r in bill.rows)
    return bool(bill.adds_up), bill.adds_up is not False, fit / max(1, len(bill.rows)), len(bill.rows)


def compare(bill: Bill, other: Bill) -> Bill:
    """What to believe of [bill], the better of two readings, now that there is another one.

    Where they differ on one row in ten or fewer, that is where the mistake was: the rest is sure, and so are those
    rows if the total is right now. Where they differ on more, the photo is so poor that both guess. Then they can
    guess alike, and even put the numbers so that they fit: three wrong rows once made the right total.
    """
    def numbers(row: Row) -> Tuple[Money, ...]:
        return row.qty, row.loose, row.free, row.rate, None if row.amount is None else round(row.amount)

    theirs, alike = [numbers(r) for r in other.rows], []
    for row in bill.rows:
        if numbers(row) in theirs:
            theirs.remove(numbers(row))
            alike.append(row)
    if len(bill.rows) - len(alike) > max(1, len(bill.rows) // 10):
        bill.unclear, bill.adds_up = True, False
        for row in bill.rows:
            row.qty_sure = row.rate_sure = False
    elif not bill.adds_up:
        for row in alike:
            row.qty_sure = row.rate_sure = row.fits
    return bill


def finite(value: object, top: float = 1e9) -> Money:
    """A number that can stand on a bill, or None."""
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    number = float(value)
    return number if math.isfinite(number) and abs(number) <= top else None
