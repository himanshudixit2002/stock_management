#!/usr/bin/env python3
"""Write the list of actions Nova can propose to a file the app is tested against.

The backend decides *what* was asked and the app carries it out, so an action
known to only one of them is a card whose button does nothing. The list is
committed; the "API contract" check on GitHub looks whether it is current, and a
Flutter test whether the app can run every entry under the same permission.

    venv/bin/python tools/export_actions.py            # write it
    venv/bin/python tools/export_actions.py --check    # fail if stale
"""

from __future__ import annotations

import json
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
os.environ.setdefault("OFFLINE_MODE", "1")

OUT = ROOT / "actions.json"


def render() -> str:
    import actions

    return json.dumps(actions.catalogue(), indent=2, ensure_ascii=False) + "\n"


if __name__ == "__main__":
    text = render()
    if "--check" in sys.argv:
        if not OUT.exists() or OUT.read_text() != text:
            sys.exit("actions.json is stale. Run: python tools/export_actions.py")
        print("actions.json matches actions.py.")
    else:
        OUT.write_text(text)
        print(f"wrote {OUT}")
