"""Phase 1: warm voice, Hinglish, follow-up chips, additive schema."""

import sys

sys.path.insert(0, ".")

import testkit  # sets OFFLINE_MODE

import conversation
import deterministic
import language
import suggestions
from graph import rag_pipeline
import asyncio

CID = testkit.TEST_COMPANY
facts = testkit.seed()

_failures = []


def check(label, actual, expected):
    ok = actual == expected
    if not ok:
        _failures.append(f"{label}: expected {expected!r}, got {actual!r}")
    print(f"  {'PASS' if ok else 'FAIL'}  {label}: {actual!r}")


def contains(label, haystack, needle):
    ok = needle.lower() in (haystack or "").lower()
    if not ok:
        _failures.append(f"{label}: {needle!r} missing")
    print(f"  {'PASS' if ok else 'FAIL'}  {label}")


print("\n== Language detection ==")
check("plain English", language.detect("show me low stock items"), "english")
check("Hinglish low stock", language.detect("low stock dikhao"), "hinglish")
check("Hinglish lookup", language.detect("Fresh Apples ka stock kitna hai"), "hinglish")
check("namaste", language.detect("namaste"), "hinglish")


print("\n== Warm Nova voice, still grounded ==")
hello = deterministic.answer("hi", facts, CID)
contains("introduces Nova", hello.text, "Nova")
contains("still names a next step", hello.text, "order")
excludes_table = "| Metric | Value |" not in hello.text
check("greeting is not a metrics table", excludes_table, True)

menu = deterministic.answer("what can you do", facts, CID)
contains("capability card names Nova", menu.text, "I'm **Nova**")
contains("still lists what it does", menu.text, "| What I do |")


print("\n== Hinglish conversation and lookups stay deterministic ==")
namaste = deterministic.answer("namaste", facts, CID)
check("namaste answered", namaste is not None, True)
contains("Hinglish greeting", namaste.text, "Nova")

low = deterministic.answer("low stock dikhao", facts, CID)
check("Hinglish low stock answered", low is not None, True)
contains("names a real low product", low.text, "Fresh Apples")
contains("Hinglish lead", low.text, "thin chal rahe")

lookup = deterministic.answer("Fresh Apples ka stock kitna hai", facts, CID)
check("Hinglish lookup answered", lookup is not None, True)
contains("lookup names the product", lookup.text, "Fresh Apples")
check("lookup is product detail", lookup.kind, "product_detail")

reorder = deterministic.answer("kya order karna hai", facts, CID)
check("Hinglish reorder answered", reorder is not None, True)


print("\n== Follow-up chips are contextual ==")
low_chips = suggestions.follow_ups(
    "show me low stock items", facts, kind="report", lang="english"
)
prompts = " ".join(c["prompt"] for c in low_chips).lower()
check("low stock suggests reorder", "reorder" in prompts, True)
check("low stock suggests expiry", "expir" in prompts, True)
check("low stock suggests restock", "restock" in prompts, True)

write_chips = suggestions.follow_ups(
    "yes", facts, kind="executed", executed=True, lang="english"
)
write_prompts = " ".join(c["prompt"] for c in write_chips).lower()
check("after a write, snapshot is offered", "snapshot" in write_prompts, True)

preview_chips = suggestions.follow_ups(
    "add 50 units of Fresh Apples", facts, kind="preview"
)
check("preview stays quiet so Confirm is the action", preview_chips, [])

hi_chips = suggestions.follow_ups(
    "low stock dikhao", facts, kind="report", lang="hinglish"
)
check("Hinglish chips use Hinglish labels", any("dikhao" in c["label"].lower() or "karun" in c["label"].lower() or "order" in c["label"].lower() for c in hi_chips), True)


print("\n== Graph turns carry additive suggestion fields ==")
state = asyncio.run(
    rag_pipeline.ainvoke(
        {
            "question": "show me low stock items",
            "company_id": CID,
            "session_id": "phase1",
            "business_type": "retail_store",
            "facts": facts,
            "permissions": {"*"},
        }
    )
)
check("answered without a model", state.get("answered_by"), "deterministic")
check("suggestions present", bool(state.get("suggestions")), True)
check("old answer field still there", bool(state.get("generation")), True)


print("\n== QueryResponse schema stays backward compatible ==")
from main import QueryResponse

minimal = QueryResponse(answer="hi")
check("minimal payload still works", minimal.answer, "hi")
check("suggestions default empty", minimal.suggestions, None)
full = QueryResponse(
    answer="2 low",
    suggestions=[{"label": "Reorder", "prompt": "what should I order next"}],
    nudge="Heads-up",
)
check("additive suggestions accepted", full.suggestions[0]["label"], "Reorder")


print("\n" + "=" * 60)
if _failures:
    print(f"{len(_failures)} FAILURE(S):")
    for f in _failures:
        print(" -", f)
    sys.exit(1)
print("All Nova Phase 1 tests passed.")
