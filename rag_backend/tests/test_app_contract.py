"""The app reads what this server sends. ``replies_for_app.json`` is what its tests read."""

import asyncio
import importlib.util
import glob
import json
import os
import re

ROOT = os.path.join(os.path.dirname(__file__), "..")


def _shape(value, path=""):
    """Every field with its kind of value, whatever the value is."""
    if isinstance(value, dict):
        return {p for k, v in value.items() for p in _shape(v, f"{path}.{k}")}
    if isinstance(value, list):
        return {p for v in value for p in _shape(v, f"{path}[]")} or {f"{path}[]"}
    return {f"{path}: {'number' if isinstance(value, (int, float)) and not isinstance(value, bool) else type(value).__name__}"}


def test_the_app_is_tested_with_what_this_server_sends():
    spec = importlib.util.spec_from_file_location("record_replies", os.path.join(ROOT, "tools", "record_replies.py"))
    tool = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(tool)
    with open(os.path.join(ROOT, "replies_for_app.json"), encoding="utf-8") as handle:
        recorded = json.load(handle)
    now = asyncio.run(tool.replies())
    assert set(now) == set(recorded)
    for name, reply in now.items():
        assert _shape(reply) == _shape(recorded[name]), f"{name}: run tools/record_replies.py, then the app's tests"


def test_every_page_it_offers_is_one_the_app_has():
    with open(os.path.join(ROOT, "handbook.json"), encoding="utf-8") as handle:
        pages = {name for page in json.load(handle)["pages"] for name in (page["id"], *page.get("was", ()))}
    offered = {}
    for path in glob.glob(os.path.join(ROOT, "*.py")):
        with open(path, encoding="utf-8") as handle:
            for page in re.findall(r'"open": "(\w+)"', handle.read()):
                offered[page] = os.path.basename(path)
    assert offered
    assert not {page: where for page, where in offered.items() if page not in pages}
