#!/usr/bin/env python3
"""Writes replies_for_app.json: what this server really sends, for the app's own tests.

    venv/bin/python tools/record_replies.py

One reply of every kind the app draws: figures, a card, a question with answers to tap,
two answers at once. ``test/services/nova_replies_test.dart`` reads them with the app's
own code, and ``tests/test_app_contract.py`` fails here when the server would send
something else now.
"""

import asyncio
import json
import os
import sys
from typing import Any, Dict, List

os.environ["OFFLINE_MODE"] = "1"
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

import nova  # noqa: E402
from asks import Ask, Thing  # noqa: E402
from evals import exam  # noqa: E402
from facts import fact_store  # noqa: E402
import reader  # noqa: E402

OUT = os.path.join(os.path.dirname(__file__), "..", "replies_for_app.json")
SHOP = "replies_for_app"
# What was asked, and the forms a model would have read in it.
TALKS: Dict[str, List[Any]] = {
    "a list": [("kya kam hai", [Ask(about="low")])],
    "one product": [("vim bar kitna hai", [Ask(about="stock", things=[Thing("Vim Bar 200g")])])],
    "sales": [("sales in the last 30 days", [Ask(about="sales", when="last_days", days=30)])],
    "best sellers": [("best sellers", [Ask(about="best_sellers")])],
    "side by side": [("compare maggi and parle g", [Ask(about="details", things=[Thing("Maggi"), Thing("Parle-G")])])],
    "two times": [("last 7 days against last 30", [Ask(about="sales", when="last_days", days=7), Ask(about="sales", when="last_days", days=30)])],
    "stock worth": [("what is my stock worth", [Ask(about="worth")])],
    "who owes": [("who owes me", [Ask(about="owed")])],
    "nothing there": [("kya aaya", [Ask(about="came_in", when="today")])],
    "a card for the server": [("add 20 maggi", [Ask(do="stock_in", things=[Thing("Maggi", 20)])])],
    "a card for the app": [("sharma ne 5000 diye", [Ask(do="payment", party="Sharma", amount=5000)])],
    "a card for many": [("order what is low", [Ask(do="order", every="to_buy")])],
    "a card that warns": [("maggi 9 mein", [Ask(do="price", things=[Thing("Maggi")], amount=9)])],
    "which one": [("amul 5 aaye", [Ask(do="stock_in", things=[Thing("amul", 5)])])],
    "how many": [("maggi add karo", [Ask(do="stock_in", things=[Thing("Maggi")])])],
    "done": [("add 20 maggi", [Ask(do="stock_in", things=[Thing("Maggi", 20)])]), ("yes", [])],
    "an order made": [("order 30 sugar", [Ask(do="order", things=[Thing("Sugar", 30)])]), ("yes", [])],
    "two answers": [("bikri aur udhaar", [Ask(about="sales", when="today"), Ask(about="owed")])],
    "advice": [("should i order 100 maggi", [Ask(do="advice", about="to_buy", things=[Thing("Maggi", 100)])])],
    "hello": [("hello", [Ask(do="chat", words="hello")])],
    "not the shop's": [("cricket", [Ask(do="not_shop")])],
    "unclear": [("maggi ka dekho", [Ask(do="unsure", maybe=["Maggi kitna hai", "Maggi ka rate"])])],
}


def _steady(value: Any, key: str = "") -> Any:
    """[value] without what is different every time."""
    if key in {"action_id", "expires_at", "as_of", "latency_ms"}:
        return {"action_id": "a1", "expires_at": "2027-01-01T00:00:00+00:00", "as_of": "2027-01-01T00:00:00+00:00", "latency_ms": 12}[key]
    if isinstance(value, dict):
        return {k: _steady(v, k) for k, v in value.items()}
    return [_steady(v) for v in value] if isinstance(value, list) else value


async def replies() -> Dict[str, Dict[str, Any]]:
    out = {}
    real = reader.read
    for name, turns in TALKS.items():
        exam.shop(SHOP)
        reply: Dict[str, Any] = {}
        for line, forms in turns:
            async def read(*_: Any, forms: List[Ask] = forms, **__: Any) -> reader.Read:
                return reader.Read([Ask(**vars(f)) for f in forms], "model", "en")

            reader.read = read  # type: ignore[assignment]
            reply = await nova.turn(nova.Line(line, SHOP, name, {"*"}, app_can=True), fact_store.get(SHOP))
        for only_here in ("did", "model_calls", "streamed"):
            reply.pop(only_here, None)
        out[name] = _steady({**reply, "latency_ms": 12})
    reader.read = real  # type: ignore[assignment]
    return out


def main() -> int:
    found = asyncio.run(replies())
    with open(OUT, "w", encoding="utf-8") as handle:
        json.dump(found, handle, ensure_ascii=False, indent=1)
        handle.write("\n")
    print(f"{len(found)} replies")
    return 0


if __name__ == "__main__":
    sys.exit(main())
