"""What the places of a shop are called now.

"Godown" can be called "Back room" from one moment to the next, or be closed, while products,
bills and moves still say Godown. The app keeps "Godown is called Back room now" in
``settings.oldPlaceNames`` and reads everything by it (``lib/utils/place_names.dart``, with the
same rules). Without it Nova would know two places where there is one.
"""

from __future__ import annotations

from typing import Any, Dict, List

_TO = " → "


def _map(value: Any) -> Dict[str, Any]:
    return value if isinstance(value, dict) else {}


def _count(value: Any) -> int:
    try:
        return int(value or 0)
    except (TypeError, ValueError):
        return 0


class PlaceNames:
    def __init__(self, settings: Any):
        settings = _map(settings)
        self._old = {str(k): str(v).strip() for k, v in _map(settings.get("oldPlaceNames")).items() if str(v or "").strip()}
        self._places = {str(p) for p in settings.get("locations") or []}
        self._closed = set(_map(settings.get("closedPlaces")))

    @classmethod
    def of_shop(cls, company: Any) -> "PlaceNames":
        """From the document of a shop, or a snapshot of it."""
        data = company.to_dict() if hasattr(company, "to_dict") else company
        return cls(_map(data).get("settings"))

    def __bool__(self) -> bool:
        return bool(self._old)

    def _follow(self, name: str, past: bool) -> str:
        for _ in self._old:
            if name in self._places or name not in self._old or past and name in self._closed:
                break
            name = self._old[name]
        return name

    def of(self, place: str) -> str:
        """Where goods of [place] are now: under its new name, or where they went when it was closed."""
        return self._follow(place, past=False)

    def said(self, stored: str) -> str:
        """A line of the past. A closed place keeps its name there, since that is where it happened."""
        return _TO.join(self._follow(place, past=True) for place in stored.split(_TO)) if self._old else stored

    def counts(self, stored: Any) -> Dict[str, int]:
        """How many of a product are where."""
        found: Dict[str, int] = {}
        for place, n in _map(stored).items():
            now = self.of(str(place))
            found[now] = found.get(now, 0) + _count(n)
        return found

    @property
    def before(self) -> Dict[str, str]:
        """{a name from before: the place that is meant by it now}"""
        return {name: self.of(name) for name in self._old if name not in self._places}

    def read(self, raw: Dict[str, Any]) -> Dict[str, Any]:
        """The documents of a shop with the names of today, or [raw] itself where nothing has another."""
        if not self._old:
            return raw
        found = dict(raw)
        found["products"] = [
            {**p, **{k: self.counts(p[k]) for k in ("locationQuantities", "heldLocationQuantities") if p.get(k)}} for p in raw.get("products") or []
        ]
        found["transactions"] = [{**t, "location": self.said(str(t["location"]))} if t.get("location") else t for t in raw.get("transactions") or []]
        for bills in ("unpaid", "invoices"):
            if raw.get(bills):
                found[bills] = [{**b, "items": self._lines(b.get("items"))} for b in raw[bills]]
        return found

    def _lines(self, items: Any) -> List[Any]:
        return [{**i, "location": self.said(str(i["location"]))} if isinstance(i, dict) and i.get("location") else i for i in items or []]
