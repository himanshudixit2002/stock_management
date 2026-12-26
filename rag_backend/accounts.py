"""The sign-in accounts. Firebase keeps them apart from the database.

An account says who may sign in and with what. Which shops somebody is in lies in the
database, so one can be there without the other: an account whose record was deleted, or a
record whose account is gone. Only the server can read or change another person's account.
"""

from __future__ import annotations

import re
import secrets
import time
from typing import Any, Dict, List, NamedTuple, Optional, Sequence

import db

# A helper's key is an account too, on a name without a mailbox. As ``PersonKey`` in the app.
_KEY = re.compile(r"^([a-hj-np-z2-9]{8})@key\.(?:smartshelfkart\.com|gpbstockinventory\.web\.app)$")
_EMAIL = re.compile(r"^[^@\s]{1,64}@[^@\s]+\.[^@\s]{2,}$")
# No letters that are taken for another one: it is read out on the phone.
_SIGNS = "abcdefghjkmnpqrstuvwxyz23456789"
_AT_ONCE = 1000                              # as many as Firebase deletes in one call


class AccountError(Exception):
    """``code``: email_taken | bad_email | none | unavailable."""

    def __init__(self, code: str, message: str):
        super().__init__(message)
        self.code, self.message = code, message


class Account(NamedTuple):
    uid: str
    email: str = ""
    name: str = ""
    blocked: bool = False
    verified: bool = False
    # Milliseconds, or None when it never happened.
    made: Optional[int] = None
    signed_in: Optional[int] = None
    # When an app of theirs last renewed its pass: about once an hour while it is open.
    seen: Optional[int] = None
    # No pass from before this is good: they were signed out then, or got another password.
    good_from: Optional[int] = None

    @property
    def key(self) -> str:
        """The number of the key, or "" for a real email."""
        return key_of(self.email)


def key_of(email: str) -> str:
    found = _KEY.match((email or "").lower())
    return found.group(1).upper() if found else ""


def key_password(number: str, digits: str) -> str:
    """What Firebase takes for the password of a key. As ``PersonKey.passwordOf``."""
    return f"Key.{digits}.{number.lower()}"


def new_digits() -> str:
    """Six digits, but none that somebody would try first. As ``PersonKey.newDigits``."""
    while True:
        digits = "".join(secrets.choice("0123456789") for _ in range(6))
        steps = {int(b) - int(a) for a, b in zip(digits, digits[1:])}
        if len(set(digits)) >= 3 and not (len(steps) == 1 and abs(next(iter(steps))) <= 1):
            return digits


def new_password() -> str:
    """One that can be read out: "tk7m-3wqa-9xpc"."""
    return "-".join("".join(secrets.choice(_SIGNS) for _ in range(4)) for _ in range(3))


def clean_email(email: str) -> str:
    said = (email or "").strip().lower()
    if not _EMAIL.match(said):
        raise AccountError("bad_email", "This email does not look right.")
    if key_of(said):
        raise AccountError("bad_email", "This is the address of a key. Give an email.")
    return said


def _auth() -> Any:
    """Firebase's own, once the server is signed in. Tests put a made-up one here."""
    from firebase_admin import auth

    db.client()
    return auth


def _seen(when: Any) -> Optional[int]:
    """When they last had the app open. An account that was made for somebody has the moment of its
    making for a sign-in, and nobody has been here yet."""
    signed = when.last_sign_in_timestamp
    return when.last_refresh_timestamp or (signed if signed and signed - (when.creation_timestamp or 0) > 1000 else None)


def _read(record: Any) -> Account:
    when = record.user_metadata
    return Account(
        uid=record.uid, email=record.email or "", name=record.display_name or "", blocked=bool(record.disabled), verified=bool(record.email_verified),
        made=when.creation_timestamp if when else None, signed_in=when.last_sign_in_timestamp if when else None,
        seen=_seen(when) if when else None, good_from=getattr(record, "tokens_valid_after_timestamp", None),
    )


def _missing(exc: Exception) -> bool:
    return type(exc).__name__ == "UserNotFoundError"


def _in_words(exc: Exception) -> AccountError:
    kind = type(exc).__name__
    if kind == "EmailAlreadyExistsError":
        return AccountError("email_taken", "This email already has an account.")
    if kind == "UserNotFoundError":
        return AccountError("none", "This sign-in account does not exist any more.")
    if kind in ("InvalidEmailError", "ValueError"):
        return AccountError("bad_email", "This email does not look right.")
    print(f"[accounts] {kind}")
    return AccountError("unavailable", "The sign-in accounts cannot be reached right now. Try again in a moment.")


def every() -> List[Account]:
    """All of them, the newest first."""
    try:
        found = [_read(one) for one in _auth().list_users().iterate_all()]
    except Exception as exc:
        raise _in_words(exc) from exc
    return sorted(found, key=lambda one: one.made or 0, reverse=True)


def _can_be(uid: str) -> bool:
    """Firebase makes a fault of an id that is none. A shop can have written anything as one."""
    return 0 < len(uid) <= 128


def of(uid: str) -> Optional[Account]:
    if not _can_be(uid):
        return None
    try:
        return _read(_auth().get_user(uid))
    except Exception as exc:
        if _missing(exc):
            return None
        raise _in_words(exc) from exc


def of_many(uids: Sequence[str]) -> Dict[str, Account]:
    """Those of [uids] who have an account."""
    from firebase_admin import auth

    uids = [uid for uid in uids if _can_be(uid)]
    try:
        found = [one for start in range(0, len(uids), 100) for one in _auth().get_users([auth.UidIdentifier(uid) for uid in uids[start:start + 100]]).users]
    except Exception as exc:
        raise _in_words(exc) from exc
    return {one.uid: _read(one) for one in found}


def with_email(email: str) -> Optional[Account]:
    try:
        return _read(_auth().get_user_by_email(email))
    except Exception as exc:
        if _missing(exc):
            return None
        raise _in_words(exc) from exc


def make(email: str, name: str = "", password: str = "") -> Account:
    try:
        return _read(_auth().create_user(email=email, password=password or new_password(), **({"display_name": name} if name else {})))
    except Exception as exc:
        raise _in_words(exc) from exc


def change(uid: str, **what: Any) -> None:
    """``email``, ``display_name``, ``password``, ``disabled``, ``email_verified``."""
    try:
        _auth().update_user(uid, **what)
    except Exception as exc:
        raise _in_words(exc) from exc


def sign_out(uid: str) -> None:
    """No app of theirs gets a new pass. One that has a fresh pass can still use it, for an hour at most."""
    try:
        _auth().revoke_refresh_tokens(uid)
    except Exception as exc:
        raise _in_words(exc) from exc


def password_link(email: str) -> str:
    """A page on which they choose a new password. It works once, and not for long."""
    try:
        return _auth().generate_password_reset_link(email)
    except Exception as exc:
        raise _in_words(exc) from exc


def try_link(email: str) -> str:
    """The same at the end of something that is done already: "" when it cannot be made just now."""
    try:
        return password_link(email)
    except AccountError:
        return ""


def remove(uids: Sequence[str]) -> int:
    """Deletes them, and says how many are gone. One that was gone already counts. When one of them
    could not be deleted that is an error, and never passed over."""
    left = list(dict.fromkeys(uids))
    for wait in (0.0, 1.2, 2.5):
        # Firebase takes one such call a second, and says no to the next.
        time.sleep(wait)
        try:
            kept = []
            for start in range(0, len(left), _AT_ONCE):
                some = left[start:start + _AT_ONCE]
                kept += [some[one.index] for one in _auth().delete_users(some).errors]
            left = kept
        except Exception as exc:
            if wait == 2.5:
                raise _in_words(exc) from exc
            continue
        if not left:
            return len(set(uids))
    raise AccountError("unavailable", "Not every sign-in account could be deleted. Try again in a moment.")
