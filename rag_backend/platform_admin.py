"""Who runs the platform, and the log of what they do.

Whoever has a record in ``superAdmins/{uid}`` may look at every company; with the level
``full`` they may also change things. No app can write that record. This server does, for
somebody who has it already, and for the owners named in ``PLATFORM_OWNERS``: they can
always get in again after proving that the mailbox is theirs, so that an emptied database
locks nobody out.

Everything done here is written into ``platformAuditLogs`` in the same step. An account
lies outside the database, so there the log first says that it is being done.
"""

from __future__ import annotations

import asyncio
import math
import os
import re
import time
from datetime import datetime, timezone
from typing import Any, Callable, Dict, List, NamedTuple, Optional

from fastapi import Header

import accounts
import auth
import db

FULL, LOOK = "full", "look"


class PlatformError(Exception):
    """Something that cannot be done, in words for whoever asked."""

    def __init__(self, code: str, message: str, status: int = 400):
        super().__init__(message)
        self.code, self.message, self.status = code, message, status


class Admin(NamedTuple):
    uid: str
    email: str = ""
    name: str = ""
    level: str = FULL


def now() -> datetime:
    return datetime.now(timezone.utc)


def database() -> Any:
    here = db.client()
    if here is None:
        raise PlatformError("unavailable", "The database cannot be reached right now. Try again in a moment.", 503)
    return here


def owners() -> List[str]:
    """Whoever owns the platform, from the settings of this server: by email, or by the uid of their
    account. With commas or semicolons between them: gcloud keeps the comma for itself."""
    said = [part for part in re.split(r"[,;\s]+", os.environ.get("PLATFORM_OWNERS", "")) if part]
    return [part.lower() if "@" in part else part for part in said]


def is_named(account: Optional[accounts.Account]) -> bool:
    """Whether the settings name them. By email that can be anybody who signed up with it."""
    return account is not None and (account.uid in owners() or bool(account.email) and account.email.lower() in owners())


def is_owner(account: Optional[accounts.Account]) -> bool:
    """Whether the platform is theirs: named by their uid, or by an email that was proved."""
    return account is not None and is_named(account) and (account.uid in owners() or account.verified)


def in_one_step(work: Callable[[Any], Any]) -> Any:
    """Runs [work] with a transaction. What it reads is still so when it writes; if somebody else wrote
    in between, it is run again. All reading comes before the first writing."""
    from google.cloud import firestore

    @firestore.transactional
    def run(step: Any) -> Any:
        return work(step)

    return run(database().transaction())


# ---------------------------------------------------------------------------
# Who may
# ---------------------------------------------------------------------------


def _signed_in(authorization: Optional[str], within: float = math.inf) -> accounts.Account:
    """Whoever asks, as Firebase knows them now. A pass from before they were signed out or got another
    password would be good for an hour more; not here. [within] so many seconds they gave their password."""
    claims = auth._claims(auth._bearer(authorization))
    if time.time() - int(claims.get("auth_time") or 0) > within:
        raise PlatformError("sign_in_again", "Give your password once more first.", 401)
    account = accounts.of(claims["uid"])
    if account is None or (account.good_from and int(claims.get("iat") or 0) * 1000 < account.good_from):
        raise PlatformError("signed_out", "Sign in again.", 401)
    if account.blocked:
        raise PlatformError("not_an_admin", "This account was stopped.", 403)
    return account


def _admin(authorization: Optional[str], level: str) -> Admin:
    account = _signed_in(authorization)
    record = auth._doc("superAdmins", account.uid)
    if record is None:
        raise PlatformError("not_an_admin", "Only the people who run the platform can do this.", 403)
    has = str(record.get("level") or FULL)
    if level == FULL and has != FULL:
        raise PlatformError("look_only", "You can look at everything, but not change it. Ask somebody with full rights.", 403)
    return Admin(account.uid, account.email, str(record.get("name") or account.name or ""), has)


async def may_look(authorization: Optional[str] = Header(None)) -> Admin:
    """FastAPI dependency: somebody who runs the platform."""
    return await asyncio.to_thread(_admin, authorization, LOOK)


async def may_change(authorization: Optional[str] = Header(None)) -> Admin:
    """FastAPI dependency: the same with full rights."""
    return await asyncio.to_thread(_admin, authorization, FULL)


async def signed_in(authorization: Optional[str] = Header(None)) -> accounts.Account:
    """FastAPI dependency: anybody with an account, in a shop or not."""
    return await asyncio.to_thread(_signed_in, authorization)


async def just_signed_in(authorization: Optional[str] = Header(None)) -> accounts.Account:
    """FastAPI dependency: the same, for what cannot be taken back. They gave their password just now."""
    return await asyncio.to_thread(_signed_in, authorization, 900)


# ---------------------------------------------------------------------------
# The log
# ---------------------------------------------------------------------------


def entry(admin: Admin, action: str, kind: str, target: str, name: str = "", company: str = "",
          before: Optional[Dict[str, Any]] = None, after: Optional[Dict[str, Any]] = None, state: str = "") -> Dict[str, Any]:
    said = {"actorUid": admin.uid, "actorEmail": admin.email, "action": action, "targetType": kind, "targetId": target,
            "targetName": name, "companyId": company or (target if kind == "company" else ""), "before": before, "after": after, "state": state}
    return {**{key: value for key, value in said.items() if value not in (None, "")}, "timestamp": now()}


def line_of(name: str) -> Any:
    """The place of a line that is written once and not each time it is asked for."""
    return database().collection("platformAuditLogs").document(name)


def log_in(writer: Any, admin: Admin, action: str, kind: str, target: str, line: Any = None, **more: Any) -> Any:
    """Puts the line for the log into [writer], a batch or a transaction, and gives back its place."""
    ref = line or database().collection("platformAuditLogs").document()
    writer.set(ref, entry(admin, action, kind, target, **more))
    return ref


class Doing:
    """For what cannot be one step with the log: says first that it begins, and at the end whether it was done.

        with Doing(admin, "person.create", "person", email, name=name) as line:
            ...
            line.target = uid
            line.after = {"companies": 2}
    """

    def __init__(self, admin: Admin, action: str, kind: str, target: str, **more: Any):
        self.what = entry(admin, action, kind, target, **more)
        self.after: Optional[Dict[str, Any]] = self.what.get("after")
        self.target = target

    def __enter__(self) -> "Doing":
        self.ref = database().collection("platformAuditLogs").document()
        self.ref.set({**self.what, "state": "begun"})
        return self

    def __exit__(self, kind: Any, exc: Any, _: Any) -> None:
        said: Dict[str, Any] = {"state": "failed" if exc is not None else "done"}
        if self.after:
            said["after"] = self.after
        if self.target != self.what["targetId"]:
            said["targetId"] = self.target
        try:
            self.ref.update(said)
        except Exception as trouble:
            print(f"[platform] the log could not be finished: {type(trouble).__name__}")


# ---------------------------------------------------------------------------
# Whoever runs the platform
# ---------------------------------------------------------------------------


def _record(uid: str) -> Any:
    return database().collection("superAdmins").document(uid)


def standing(account: accounts.Account) -> Dict[str, Any]:
    """What the app needs to know about whoever has just signed in: are they one, or could they be?
    An owner who has less than full rights can take them back."""
    record = _record(account.uid).get()
    level = str((record.to_dict() or {}).get("level") or FULL) if record.exists else ""
    return {"admin": bool(level), "level": level, "claim": "no" if level == FULL or not is_named(account) else "ready" if is_owner(account) else "verify"}


def claim(account: accounts.Account) -> Dict[str, Any]:
    """Gives an owner of the platform full rights, once the mailbox is proved to be theirs."""
    state = standing(account)
    if state["claim"] == "no":
        if state["admin"]:
            return state
        raise PlatformError("not_an_owner", "Only the people who run the platform can do this.", 403)
    if state["claim"] == "verify":
        raise PlatformError("verify_first", "Open the mail we sent to you and press the link in it. Then try again.", 403)
    admin = Admin(account.uid, account.email, account.name)
    batch = database().batch()
    batch.set(_record(account.uid), {"email": account.email, "name": account.name, "level": FULL, "addedBy": "owner", "addedAt": now()})
    log_in(batch, admin, "admin.claim", "admin", account.uid, name=account.name or account.email)
    batch.commit()
    auth.forget(account.uid)
    return standing(account)


def _everybody(step: Any) -> Dict[str, Dict[str, Any]]:
    return {snap.id: snap.to_dict() or {} for snap in database().collection("superAdmins").stream(transaction=step)}


def _full(record: Optional[Dict[str, Any]]) -> bool:
    return record is not None and str(record.get("level") or FULL) == FULL


def _may_still(here: Dict[str, Dict[str, Any]], admin: Admin) -> None:
    """Two who take each other's rights away at the same moment: the second one has none any more."""
    if not _full(here.get(admin.uid)):
        raise PlatformError("not_an_admin", "Only the people who run the platform can do this.", 403)


def add(admin: Admin, email: str, level: str) -> Dict[str, Any]:
    """Somebody new. Their mailbox has to be proved: anybody can sign up with the email of another."""
    account = accounts.with_email(accounts.clean_email(email))
    if account is None:
        raise PlatformError("no_account", "Nobody has an account with this email. Ask them to sign up first, or make one under People.", 404)
    if account.blocked:
        raise PlatformError("blocked", "This person is blocked. Let them in again first.")
    if not account.verified:
        raise PlatformError("verify_first", "Nobody has shown yet that this mailbox is theirs. Ask them to press \"Forgot password?\" on the "
                                            "sign-in page and to follow the mail. Then add them.")
    return _give_rights(admin, account, level)


def change_level(admin: Admin, uid: str, level: str) -> Dict[str, Any]:
    account = accounts.of(uid)
    if account is None:
        raise PlatformError("no_account", "This sign-in account does not exist any more.", 404)
    return _give_rights(admin, account, level, only_there=True)


def _give_rights(admin: Admin, account: accounts.Account, level: str, only_there: bool = False) -> Dict[str, Any]:
    if level not in (FULL, LOOK):
        raise PlatformError("bad_level", "Choose what they may do.")
    if account.uid == admin.uid:
        raise PlatformError("yourself", "You cannot change your own rights here. Somebody else has to.")
    if level != FULL and is_owner(account):
        raise PlatformError("is_owner", "The platform belongs to this person. The server says so.")
    name = account.name or _name_of(account.uid)

    def step(writer: Any) -> None:
        here = _everybody(writer)
        _may_still(here, admin)
        before = here.get(account.uid)
        if only_there and before is None:
            raise PlatformError("not_there", "This person does not run the platform any more.", 404)
        writer.set(_record(account.uid), {"email": account.email, "name": name, "level": level, "addedBy": admin.uid, "addedAt": now()}, merge=True)
        log_in(writer, admin, "admin.level" if before is not None else "admin.add", "admin", account.uid, name=name or account.email,
               before={"level": before.get("level") or FULL} if before is not None else None, after={"level": level})

    in_one_step(step)
    auth.forget(account.uid)
    return {"uid": account.uid, "email": account.email, "name": name, "level": level}


def drop(admin: Admin, uid: str) -> None:
    """Takes the rights away. Never those of an owner, never the last full ones, and never one's own."""
    if uid == admin.uid:
        raise PlatformError("yourself", "You cannot take yourself out. Somebody else has to.")
    if is_owner(accounts.of(uid)):
        raise PlatformError("is_owner", "The platform belongs to this person. The server says so.")

    def step(writer: Any) -> None:
        here = _everybody(writer)
        _may_still(here, admin)
        gone = here.get(uid)
        if gone is None:
            return
        writer.delete(_record(uid))
        writer.delete(database().collection("platformDoors").document(uid))
        log_in(writer, admin, "admin.remove", "admin", uid, name=str(gone.get("name") or gone.get("email") or ""), before={"level": gone.get("level") or FULL})

    in_one_step(step)
    auth.forget(uid)


def is_admin(uid: str) -> bool:
    return _record(uid).get().exists


def stays(uid: str, account: Optional[accounts.Account]) -> bool:
    """Runs or owns the platform: nobody else blocks or deletes them, or gets into their account."""
    return is_owner(account) or is_admin(uid)


def _name_of(uid: str) -> str:
    record = database().collection("users").document(uid).get().to_dict() or {}
    return str(record.get("name") or "")
