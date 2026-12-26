"""The code people join a shop with, as ``shop_code_service.dart`` in the app makes it.

It lies in two places: on the shop's own record, which says which code counts, and in
``joinCodeIndex``, which says which shop a code belongs to. A shop writes the first one
itself, so only the second one says whose a code is.

Everything here reads first and writes then, so that it can be part of a transaction
([step]): what else is written in it has to come after.
"""

from __future__ import annotations

import re
import secrets
from typing import Any, Dict, List

import platform_admin as platform

# No I, O, 0 and 1: it can be read aloud and typed.
SIGNS = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
_RIGHT = re.compile(r"^[A-Za-z0-9_-]{1,64}$")


def _index() -> Any:
    return platform.database().collection("joinCodeIndex")


def _free(step: Any = None) -> str:
    for _ in range(40):
        code = "".join(secrets.choice(SIGNS) for _ in range(6))
        if not _index().document(code).get(transaction=step).exists:
            return code
    raise platform.PlatformError("no_code", "Could not make a new code. Try again.", 503)


def of(company: Dict[str, Any]) -> str:
    """The code that stands on a shop, or "" when it has none."""
    return str(company.get("permanentJoinCode") or "").strip()


def is_right(code: str) -> bool:
    return bool(_RIGHT.match(code))


def owner_of(code: str, step: Any = None) -> str:
    """Which shop the index gives [code] to, or ""."""
    found = _index().document(code).get(transaction=step).to_dict() if is_right(code) else None
    return str((found or {}).get("companyId") or "")


def give(writer: Any, company_id: str, name: str, step: Any = None) -> str:
    """A code for a shop that has none. The shop's own record is written by whoever asks."""
    code = _free(step)
    writer.set(_index().document(code), {"companyId": company_id, "companyName": name, "createdAt": platform.now()})
    return code


def change(writer: Any, company_id: str, company: Dict[str, Any], step: Any = None) -> str:
    """A new code in the place of the old one, which lets nobody in any more. "" for a shop without one."""
    old = of(company)
    if not old:
        return ""
    own = owner_of(old, step) == company_id
    code = give(writer, company_id, str(company.get("companyName") or ""), step)
    writer.update(platform.database().collection("companies").document(company_id), {"permanentJoinCode": code})
    if own:
        writer.delete(_index().document(old))
    return code


def drop(writer: Any, company_id: str, company: Dict[str, Any], step: Any = None) -> None:
    """No code at all: people come in by an invite or a key only."""
    old = of(company)
    own = owner_of(old, step) == company_id
    writer.update(platform.database().collection("companies").document(company_id), {"permanentJoinCode": ""})
    if own:
        writer.delete(_index().document(old))


def all_of(company_id: str) -> List[Any]:
    """Where every code of a shop lies: its own, and those of its invites."""
    from google.cloud.firestore_v1.base_query import FieldFilter

    return [snap.reference for snap in _index().where(filter=FieldFilter("companyId", "==", company_id)).stream()]
