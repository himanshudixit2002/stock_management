"""Verify intent-matched visuals, honest stats gating, and real trace steps."""

import asyncio
import json
import re
import sys

sys.path.insert(0, ".")

import testkit  # sets OFFLINE_MODE

import deterministic
from graph import rag_pipeline
from main import QueryResponse, _build_trace

CID = testkit.TEST_COMPANY
facts = testkit.seed()

_failures = []


def check(label, actual, expected):
    ok = actual == expected
    if not ok:
        _failures.append(f"{label}: expected {expected!r}, got {actual!r}")
    print(f"  {'PASS' if ok else 'FAIL'}  {label}: {actual!r}")


def _extract_stats(text: str):
    m = re.search(r"\[STATS:\s*({.*?})\s*\]", text or "", re.DOTALL)
    return json.loads(m.group(1)) if m else None


def _ask(question: str):
    return asyncio.run(
        rag_pipeline.ainvoke(
            {
                "question": question,
                "company_id": CID,
                "session_id": "visuals-test",
                "business_type": "retail_store",
                "facts": facts,
                "permissions": {"*"},
            }
        )
    )


print("\n== STATS block only appears on explicit snapshot/health queries ==")
for q in [
    "show me low stock items",
    "what should i order next",
    "what is the price of Fresh Apples",
    "how many Fresh Apples do i have",
    "top 5 products by stock level",
    "what expires in 30 days",
    "what hasn't sold in 60 days",
    "who owes me money",
    "total inventory value",
]:
    res = _ask(q)
    check(f"no STATS for {q!r}", _extract_stats(res.get("generation", "")) is None, True)

for q in ["give me a stock snapshot", "inventory health audit"]:
    res = _ask(q)
    stats = _extract_stats(res.get("generation", ""))
    check(f"STATS present for {q!r}", stats is not None, True)
    if stats is not None:
        check(
            f"STATS reorder matches facts for {q!r}",
            stats.get("reorder"),
            facts.summary()["reorder_count"],
        )
        check(f"STATS pending not spoofed for {q!r}", stats.get("pending"), 0)
        check(f"STATS pending_po not spoofed for {q!r}", stats.get("pending_po"), 0)
        check(f"STATS pending_so not spoofed for {q!r}", stats.get("pending_so"), 0)


print("\n== wants_snapshot helper matches only snapshot/health queries ==")
check("low stock is not snapshot", deterministic.wants_snapshot("show low stock"), False)
check("price lookup is not snapshot", deterministic.wants_snapshot("apples price"), False)
check("snapshot detected", deterministic.wants_snapshot("give me a stock snapshot"), True)
check("health audit detected", deterministic.wants_snapshot("inventory health audit"), True)


print("\n== Intent-matched visual payloads ==")
snap = _ask("give me a stock snapshot")
check("snapshot visual is metrics", (snap.get("visual") or {}).get("type"), "metrics")

val = _ask("total inventory value")
check("valuation visual is metrics", (val.get("visual") or {}).get("type"), "metrics")

top = _ask("top 5 products by stock level")
check("top stock visual is bar_chart", (top.get("visual") or {}).get("type"), "bar_chart")
check("top stock chart has items", len((top.get("visual") or {}).get("items") or []) > 0, True)

prod = _ask("how many Fresh Apples do i have")
check("product lookup visual is product_card", (prod.get("visual") or {}).get("type"), "product_card")
check("product visual carries name", "fresh apples" in ((prod.get("visual") or {}).get("name") or "").lower(), True)

apple_bc = next(p.barcode for p in facts.products if "fresh apples" in p.name.lower())
bc_res = _ask(apple_bc)
check("bare barcode resolves to product_detail", bc_res.get("response_kind"), "product_detail")
check("bare barcode returns product_card visual", (bc_res.get("visual") or {}).get("type"), "product_card")
check("bare barcode omits STATS", _extract_stats(bc_res.get("generation", "")) is None, True)


print("\n== Real trace steps & QueryResponse additive fields ==")
trace = _build_trace(facts, top, intent=top.get("intent"), visual=top.get("visual"))
check("trace starts with live inventory load", trace[0]["kind"], "data")
check("trace records routing", any(s["kind"] == "route" for s in trace), True)
check("trace records instant answer", any(s["kind"] == "instant" for s in trace), True)
check("trace records built visual", any(s["kind"] == "visual" for s in trace), True)

cached_trace = _build_trace(facts, top, cache_hit=True, visual=top.get("visual"))
check("cache trace records cache hit", any(s["kind"] == "cache" for s in cached_trace), True)

qr = QueryResponse(answer="ok", visual=top.get("visual"), trace=trace, latency_ms=14)
check("QueryResponse carries visual", (qr.visual or {}).get("type"), "bar_chart")
check("QueryResponse carries latency_ms", qr.latency_ms, 14)

print("\n" + "=" * 60)
if _failures:
    print(f"{len(_failures)} FAILURE(S):")
    for f in _failures:
        print(" -", f)
    sys.exit(1)
print("All response visuals & trace tests passed.")
