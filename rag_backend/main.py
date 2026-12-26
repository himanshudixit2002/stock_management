"""The server behind Nova.

    chat_api.py     a question, its answer as it is made, and the voice
    photos_api.py   a supplier's bill, a film of the shelves
    setup_api.py    the talk that sets a shop up
    platform_api.py the control room of whoever runs the platform
    old_apps.py     what apps from before 1.0.42 still ask for

Who is asking, and for which shop, is proved in ``auth.py`` before anything is read.
How a question is answered begins in ``nova.py``.
"""

from __future__ import annotations

import asyncio
import os
import threading
from concurrent.futures import ThreadPoolExecutor
from contextlib import asynccontextmanager
from typing import Any, AsyncIterator, Dict

import uvicorn
from dotenv import load_dotenv
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

load_dotenv()

import chat_api
import db
import model
import old_apps
import photos_api
import platform_api
import setup_api


@asynccontextmanager
async def _open(_: FastAPI) -> AsyncIterator[None]:
    # Most of the work is waiting for the database, in threads. Python gives one processor five.
    asyncio.get_running_loop().set_default_executor(ThreadPoolExecutor(max_workers=32, thread_name_prefix="work"))
    yield


app = FastAPI(title="SmartShelfKart assistant", description="Answers about a shop, from the shop's own records.", lifespan=_open)

# The app's own addresses only. This was "*" once, and any page on the internet could ask.
_ORIGINS = [
    "https://stockmanagement-27af8.web.app",
    "https://stockmanagement-27af8.firebaseapp.com",
    "https://gpbstockinventory.web.app",
    "https://gpbstockinventory.firebaseapp.com",
    "https://smartshelfkart.com",
    "https://www.smartshelfkart.com",
    "http://localhost:8080",
    "http://127.0.0.1:8080",
]
for _more in os.environ.get("ALLOWED_ORIGINS", "").split(","):
    _origin = _more.strip().rstrip("/")
    if _origin and _origin != "*" and _origin not in _ORIGINS:
        _ORIGINS.append(_origin)

app.add_middleware(
    CORSMiddleware,
    allow_origins=_ORIGINS,
    allow_credentials=False,
    allow_methods=["GET", "POST", "OPTIONS"],
    allow_headers=["Content-Type", "Authorization", "x-company-id", "x-device-id"],
)
for _part in (chat_api, photos_api, setup_api, platform_api, old_apps):
    app.include_router(_part.router)
platform_api.listen(app)


@app.get("/health")
async def health() -> Dict[str, Any]:
    """Open to anybody, for Cloud Run, so it says nothing about any shop."""
    state = model.health()
    return {
        "status": "ok",
        "provider": state["provider"],
        "models": state["models"],
        # False while Google refuses the model: only what needs none is answered then.
        "model_answering": state["answering"],
    }


def _wake_up() -> None:
    """Signs in to Google and opens the database before the first question, not during it."""
    db.client()
    model.warm()


if os.environ.get("K_SERVICE") or os.environ.get("FLY_APP_NAME"):
    threading.Thread(target=_wake_up, daemon=True).start()


if __name__ == "__main__":
    uvicorn.run(app, host="0.0.0.0", port=8000)
