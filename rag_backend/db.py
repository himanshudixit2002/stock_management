"""The shop database, or None where there is none to reach.

``OFFLINE_MODE=1`` keeps tests and experiments away from it: they use the
shops in ``local_shop.py``.
"""

from __future__ import annotations

import os
import threading
import time
from typing import Any

PROJECT = (os.environ.get("GCP_PROJECT") or "").strip() or "stockmanagement-27af8"

_client: Any = None
_opening = threading.Lock()
_not_before = 0.0


def client() -> Any:
    """The database. Whoever comes while it is being opened waits for it: "no database"
    would tell a member of the shop that they are none."""
    global _client, _not_before
    if os.environ.get("OFFLINE_MODE") == "1":
        return None
    if _client is not None:
        return _client
    with _opening:
        if _client is None and time.monotonic() >= _not_before:
            _client = _open()
            # What failed may work in a moment, but not for everybody at once.
            _not_before = time.monotonic() + 2.0
        return _client


def _open() -> Any:
    try:
        import firebase_admin

        if not firebase_admin._apps:
            firebase_admin.initialize_app(options={"projectId": PROJECT})
        if os.environ.get("FIRESTORE_EMULATOR_HOST"):
            # The emulator takes no credentials, but the admin client insists on
            # finding some before it will look at where it is pointed.
            from google.auth.credentials import AnonymousCredentials
            from google.cloud.firestore import Client

            return Client(project=PROJECT, credentials=AnonymousCredentials())
        from firebase_admin import firestore

        return firestore.client()
    except Exception as exc:
        print(f"[db] no database here: {type(exc).__name__}: {str(exc)[:160]}")
        return None


def company(company_id: str) -> Any:
    """The company's document, or None without a database."""
    here = client()
    return None if here is None else here.collection("companies").document(company_id)
