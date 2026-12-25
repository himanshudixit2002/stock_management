"""One line in the log for each thing that was asked. Never what was asked.

How many questions needed the model, how long people waited and what it cost can all
be read from these lines in Cloud Logging (``jsonPayload.event="turn"``). A shop is
only a number here, the same one every time, so that its lines can be told apart from
another's.
"""

from __future__ import annotations

import hashlib
import json
import os
from typing import Any, Dict

_SALT = os.environ.get("LOG_SALT", "nova")
# Dollars for a million tokens in and out, of the quick model. For a rough sum only.
_IN, _OUT = 0.30, 2.50


def shop(company_id: str) -> str:
    return hashlib.sha256(f"{_SALT}:{company_id}".encode("utf-8")).hexdigest()[:10]


def note(event: str, **fields: Any) -> None:
    print(json.dumps({"event": event, "severity": fields.pop("severity", "INFO"), **fields}, ensure_ascii=False, default=str), flush=True)


def turn(company_id: str, reply: Dict[str, Any], spoken: bool, used: Dict[str, int]) -> None:
    note(
        "turn", shop=shop(company_id), did=reply.get("did"), by=reply.get("answered_by"), kind=reply.get("response_kind"),
        ms=reply.get("latency_ms"), calls=reply.get("model_calls"), spoken=spoken, changed=len(reply.get("executed_actions") or []),
        tokens_in=used.get("input_tokens", 0), tokens_out=used.get("output_tokens", 0),
        usd=round((used.get("input_tokens", 0) * _IN + used.get("output_tokens", 0) * _OUT) / 1e6, 6),
    )


def failed(where: str, exc: BaseException) -> None:
    """Something fell over. The kind of error and the place, not the words that led to it."""
    at = exc.__traceback__
    while at is not None and at.tb_next is not None:
        at = at.tb_next
    note("failed", severity="ERROR", where=where, error=type(exc).__name__, at=f"{os.path.basename(at.tb_frame.f_code.co_filename)}:{at.tb_lineno}" if at else "")
