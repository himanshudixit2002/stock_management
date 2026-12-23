#!/usr/bin/env python3
"""Turns the examples in meanings.txt into meanings.vectors.json.

Run it after changing meanings.txt. It asks Google for each example once, about
600 short sentences, and needs the same sign-in as the server: application
default credentials, a GEMINI_API_KEY, or ``gcloud auth login`` on a developer's
machine.

    venv/bin/python tools/build_meanings.py
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

import embedder  # noqa: E402
import understanding  # noqa: E402


def _signed_in() -> None:
    """Uses the developer's gcloud sign-in where there is no other."""
    import google.auth
    from google.auth.exceptions import DefaultCredentialsError
    from google.auth.transport.requests import AuthorizedSession
    from google.oauth2.credentials import Credentials

    import llm

    embedder.TIMEOUT_SECONDS = 20.0
    if llm._gemini_key():
        return
    try:
        google.auth.default()
    except DefaultCredentialsError:
        token = subprocess.check_output(["gcloud", "auth", "print-access-token"], text=True).strip()
        embedder._client = AuthorizedSession(Credentials(token))


def main() -> int:
    _signed_in()
    texts = [understanding.fill(e) for _, e in understanding.examples()]

    def one(text: str):
        for _ in range(4):
            try:
                return embedder.unit(list(embedder._ask_google(" ".join(text.lower().split())))[: embedder.SIZE])
            except Exception as exc:
                last = exc
        raise last

    with ThreadPoolExecutor(12) as pool:
        vectors = [understanding.pack(v) for v in pool.map(one, texts)]
    with open(understanding.VECTORS, "w", encoding="utf-8") as handle:
        json.dump({"of": understanding.fingerprint(), "vectors": vectors}, handle, indent=0)
        handle.write("\n")
    print(f"{len(vectors)} examples of {len(understanding.meanings())} meanings")
    return 0


if __name__ == "__main__":
    sys.exit(main())
