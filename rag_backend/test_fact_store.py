"""Loading shop snapshots: one shared load per shop, nothing kept past its use.

A load holds a whole shop in memory. The backend runs as one small instance for
every shop, so loading the same one twice at once, or keeping shops nobody is
using, is what would run it out of memory.
"""

import testkit  # sets OFFLINE_MODE  # noqa: F401  (must come before facts)

import threading
import time
from concurrent.futures import ThreadPoolExecutor

from facts import FactStore, InventoryFacts


class _Store(FactStore):
    """A store whose loads are counted, and can be held open."""

    def __init__(self, ttl_seconds=60.0, during=None):
        super().__init__(ttl_seconds=ttl_seconds)
        self.built = []
        self.during = during or (lambda store, company_id: time.sleep(0.05))

    def _build(self, company_id):
        version = self.version(company_id)
        self.built.append(company_id)
        self.during(self, company_id)
        return InventoryFacts(
            company_id=company_id, version=version, generated_at=time.time(), window_days=90, products=[]
        ).index()


def test_people_arriving_together_share_one_load():
    store = _Store()
    with ThreadPoolExecutor(8) as pool:
        got = list(pool.map(lambda _: store.get("big"), range(8)))
    assert store.built == ["big"]
    assert all(facts is got[0] for facts in got)


def test_one_shop_loading_does_not_hold_up_another():
    # Each load waits for the other to start, so this only ends if both run.
    both = threading.Barrier(2, timeout=5)
    store = _Store(during=lambda s, cid: both.wait())
    with ThreadPoolExecutor(2) as pool:
        list(pool.map(store.get, ["a", "b"]))
    assert sorted(store.built) == ["a", "b"]


def test_force_never_settles_for_a_load_that_began_earlier():
    started, finish = threading.Event(), threading.Event()

    def during(store, cid):
        started.set()
        if len(store.built) == 1:
            finish.wait(5)

    store = _Store(during=during)
    with ThreadPoolExecutor(2) as pool:
        first = pool.submit(store.get, "shop")
        assert started.wait(5)
        forced = pool.submit(store.get, "shop", True)
        time.sleep(0.05)
        finish.set()
        assert forced.result() is not first.result()
    assert len(store.built) == 2


def test_a_write_during_a_load_is_seen_by_the_next_reader():
    store = _Store(during=lambda s, cid: s.bump(cid) if len(s.built) == 1 else None)
    store.get("shop")
    assert store.get("shop").version == 1
    assert len(store.built) == 2


def test_snapshots_of_shops_no_longer_in_use_are_dropped():
    store = _Store(ttl_seconds=0.1, during=lambda s, cid: None)
    store.get("morning-shop")
    time.sleep(0.15)
    store.get("evening-shop")
    assert list(store._cache) == ["evening-shop"]
