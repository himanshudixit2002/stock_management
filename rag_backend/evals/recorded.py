"""Real embeddings for the sentences in ``meaning.py``, kept in a file.

So that the tests judge what Google really said, need no network, and give the
same result twice. ``RECORD=1`` asks for the ones that are missing.
"""

from __future__ import annotations

import base64
import json
import os
import struct
from typing import Dict, List, Optional

import embedder
import understanding

PATH = os.path.join(os.path.dirname(__file__), "meaning.vectors.json")


class Recorded:
    def __init__(self) -> None:
        self.known: Dict[str, str] = {}
        if os.path.exists(PATH):
            with open(PATH, encoding="utf-8") as handle:
                stored = json.load(handle)
            if stored.get("model") == embedder.MODEL:
                self.known = stored["vectors"]
        self.missing: List[str] = []
        self.recording = os.environ.get("RECORD") == "1"

    def __call__(self, text: str) -> Optional[List[float]]:
        if text not in self.known:
            if not self.recording:
                self.missing.append(text)
                return None
            vector = embedder.unit(list(embedder._ask_google(text))[: embedder.SIZE])
            self.known[text] = understanding.pack(vector)
        return list(struct.unpack(f"{embedder.SIZE}b", base64.b64decode(self.known[text])))

    def save(self) -> None:
        with open(PATH, "w", encoding="utf-8") as handle:
            json.dump({"model": embedder.MODEL, "vectors": dict(sorted(self.known.items()))}, handle, ensure_ascii=False, indent=0)
            handle.write("\n")
