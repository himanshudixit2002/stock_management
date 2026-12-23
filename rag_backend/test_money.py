"""Amounts in answers are grouped the way the app groups them on its cards."""

import asyncio
from types import SimpleNamespace

import pytest

import testkit  # noqa: F401  (sets OFFLINE_MODE before main is imported)
import knowledge_graph
import main
import money


@pytest.fixture(autouse=True)
def _clean_symbol():
    yield
    money.use("")


@pytest.mark.parametrize(
    "symbol, value, said",
    [
        ("₹", 999, "₹999.00"),
        ("₹", 99999, "₹99,999.00"),
        ("₹", 100000, "₹1,00,000.00"),
        ("₹", 328381.2, "₹3,28,381.20"),
        ("₹", 12345678.9, "₹1,23,45,678.90"),
        ("₹", -328381.2, "-₹3,28,381.20"),
        ("Rs.", 328381.2, "Rs.3,28,381.20"),
        ("INR", 328381.2, "INR3,28,381.20"),
        ("$", 328381.2, "$328,381.20"),
        ("AED", 12345678.9, "AED12,345,678.90"),
        # No symbol loaded: the app falls back to rupees, so do the same.
        ("", 328381.2, "3,28,381.20"),
    ],
)
def test_amounts_are_grouped_for_the_shop_currency(symbol, value, said):
    money.use(symbol)
    assert money.money(value) == said


@pytest.mark.parametrize("symbol", ["₹", "$"])
def test_an_amount_offered_as_a_button_reads_back_as_itself(symbol):
    # Tapping "₹3,28,381.20" sends that text back as the answer.
    money.use(symbol)
    assert "328381.20" in knowledge_graph.words(money.money(328381.2))


@pytest.mark.parametrize("symbol, lost, tied", [("₹", "₹2,50,000.00", "₹3,28,381.20"), ("$", "$250,000.00", "$328,381.20")])
def test_alerts_on_home_show_amounts_like_the_rest_of_the_app(monkeypatch, symbol, lost, tied):
    def product(**kwargs):
        return SimpleNamespace(**{"barcode": "1", "needs_reorder": False, "days_of_supply": 0, "lead_time_days": 7, **kwargs})

    facts = SimpleNamespace(
        currency=symbol, window_days=90, history_is_reliable=True,
        products=[
            product(name="Television", quantity=0, daily_burn_rate=5, selling_price=50000, health="out", cost_value=0),
            product(name="Freezer", quantity=1, daily_burn_rate=0, selling_price=1, health="dead_stock", cost_value=328381.2),
        ],
    )
    monkeypatch.setattr(main.fact_store, "get", lambda company_id: facts)
    said = [a["description"] for a in asyncio.run(main.detect_anomalies(company_id="c"))["anomalies"]]
    assert f"roughly {lost} of revenue" in said[0]
    assert f"with {tied} of capital" in said[1]
