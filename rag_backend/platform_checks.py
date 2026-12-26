"""What does not fit together on the platform, and the repair for each.

An account lies in one place and its record in another, a code and a key point to a shop
from outside of it, a counter stands beside what it counts. Each of these can come apart:
a step that broke off, a record deleted by hand. Nobody sees it until somebody cannot sign
in. This looks at all of them at once.

It names what it found by an id; the words are the app's (``health_words`` there).
"""

from __future__ import annotations

import time
from typing import Any, Callable, Dict, List, NamedTuple

import accounts
import auth
import platform_admin as platform
import platform_companies as companies
import platform_people as people
import shop_codes
from platform_admin import Admin, PlatformError, in_one_step

# So many are named. The number beside them is always the true one.
NAMED = 200
# Somebody who signs up is written down in several steps. What is younger is not looked at yet.
NEW_SECONDS = 600


def _all(collection: str, *fields: str) -> Dict[str, Dict[str, Any]]:
    return {snap.id: snap.to_dict() or {} for snap in platform.database().collection(collection).select(list(fields)).stream()}


def _is_new(seconds: float) -> bool:
    return time.time() - seconds < NEW_SECONDS


def look() -> Dict[str, Any]:
    """Every check, with what it found."""
    every = {one.uid: one for one in accounts.every()}
    codes, tags = _all("joinCodeIndex", "companyId", "companyName"), _all("keyTags", "companyId", "shop", "name")
    records = _all("users", "name", "email", "companyId", "companyName", "companyMemberships", "createdAt")
    shops = _all("companies", "companyName", "adminUid", "permanentJoinCode", "status", "erasing")

    def shop(company_id: str) -> str:
        return people.name_of(shops[company_id]) if company_id in shops else company_id

    def person(uid: str) -> str:
        record, account = records.get(uid) or {}, every.get(uid)
        return str(record.get("name") or record.get("email") or (account.email if account else "") or uid)

    def is_new(uid: str) -> bool:
        made = (records.get(uid) or {}).get("createdAt")
        return hasattr(made, "timestamp") and _is_new(made.timestamp())

    used: Dict[str, List[str]] = {}
    for company_id, company in shops.items():
        if shop_codes.of(company):
            used.setdefault(shop_codes.of(company), []).append(company_id)

    def gives(code: str) -> str:
        """Which shop the index gives a code to."""
        return str((codes.get(code) or {}).get("companyId") or "")

    gone = {uid: [one for one in people.shops_on(record) if one["companyId"] not in shops] for uid, record in records.items()}
    found = {
        # They can sign in, and the app knows nothing of them. The email cannot sign up again.
        "account_without_record": [{"id": one.uid, "name": one.email or one.name or one.uid, "at": one.made} for one in every.values()
                                   if one.uid not in records and not _is_new((one.made or 0) / 1000)],
        # A record nobody can sign in to any more.
        "record_without_account": [{"id": uid, "name": person(uid), "detail": shop(str(record.get("companyId") or ""))} for uid, record in records.items()
                                   if uid not in every and not is_new(uid)],
        "company_gone": [{"id": uid, "name": person(uid), "detail": ", ".join(str(one.get("companyName") or one["companyId"]) for one in lost)} for uid, lost in gone.items() if lost],
        "company_without_owner": [{"id": company_id, "name": shop(company_id)} for company_id, company in shops.items()
                                  if company.get("status") != "deleted" and (company.get("adminUid") not in records or company.get("adminUid") not in every)],
        # The one the index gives it to keeps it.
        "same_code": [{"id": company_id, "name": shop(company_id), "detail": code} for code, both in used.items() if len(both) > 1
                      for company_id in both if company_id != (gives(code) if gives(code) in both else both[0])],
        "code_not_in_index": [{"id": both[0], "name": shop(both[0]), "detail": code} for code, both in used.items() if len(both) == 1 and gives(code) != both[0]],
        "code_to_nowhere": [{"id": code, "name": code, "detail": str(entry.get("companyName") or "")} for code, entry in codes.items() if entry.get("companyId") not in shops],
        "key_to_nowhere": [{"id": number, "name": str(tag.get("name") or number), "detail": str(tag.get("shop") or "")} for number, tag in tags.items() if tag.get("companyId") not in shops],
        "leftovers": [{"id": one, "name": one} for one in companies.leftovers(shops)],
        "half_erased": [{"id": company_id, "name": shop(company_id)} for company_id, company in shops.items() if company.get("erasing")],
    }
    return {
        "checked": {"companies": len(shops), "people": len(records), "accounts": len(every), "codes": len(codes), "keys": len(tags)},
        "found": [{"id": key, "count": len(items), "items": items[:NAMED]} for key, items in found.items()],
    }


# ---------------------------------------------------------------------------
# Repairs
# ---------------------------------------------------------------------------


class Round(NamedTuple):
    """What one round of a repair came to: whom it was done for, what is left for the next, and how
    many records went."""

    done: List[str] = []
    left: List[str] = []
    records: int = 0


def _each(one: Callable[[Admin, str], str]) -> Callable[[Admin, List[str], float], Round]:
    """Repairs one after the other, as far as the time goes. [one] gives back the name it was done
    for, or "" when there was nothing to do any more."""

    def run(admin: Admin, ids: List[str], until: float) -> Round:
        done: List[str] = []
        for at, item in enumerate(ids):
            if time.monotonic() > until:
                return Round(done, ids[at:])
            name = one(admin, item)
            if name:
                done.append(name)
        return Round(done)

    return run


def _delete_accounts(_: Admin, uids: List[str], until: float) -> Round:
    """Only of people who have no record by now and own nothing, never of whoever runs or owns the
    platform, and never of somebody who is blocked: their email could then sign up again."""
    ready: Dict[str, str] = {}
    left: List[str] = []
    for start in range(0, len(uids), 100):
        some = uids[start:start + 100]
        if time.monotonic() > until:
            left += some
            continue
        records = people.records_of(some)
        for uid, account in accounts.of_many(some).items():
            if uid not in records and not account.blocked and not platform.is_named(account) and not platform.is_admin(uid) and not people.owned_by(uid):
                ready[uid] = account.email or account.name or uid
    if ready:
        accounts.remove(list(ready))
        for uid in ready:
            auth.forget(uid)
    return Round(list(ready.values()), left)


def _write_record(_: Admin, uid: str) -> str:
    """Gives them a record without a company: they can sign in, and open or join a shop."""
    account = accounts.of(uid)
    if account is None or account.key or people.record_of(uid) is not None:
        return ""
    name = account.name or account.email.split("@")[0]
    blocked = {"blocked": True, "blockedNote": "", "blockedAt": platform.now(), "blockedBy": "platform"} if account.blocked else {}
    people.record_ref(uid).set({**people.new_record(uid, name, account.email), **blocked}, merge=True)
    return account.email or name


def _delete_record(_: Admin, uid: str) -> str:
    if accounts.of(uid) is not None or people.owned_by(uid):
        return ""

    def write(step: Any) -> str:
        record = people.record_of(uid, step)
        if record is None:
            return ""
        for one in people.shops_on(record):
            people._leave(step, one["companyId"], uid)
        step.delete(people.record_ref(uid))
        return str(record.get("name") or record.get("email") or uid)

    name = in_one_step(write)
    auth.forget(uid)
    return name


def _free_person(_: Admin, uid: str) -> str:
    """Takes companies that are gone off their record, so that the app offers them a way on."""

    def write(step: Any) -> str:
        record = people.record_of(uid, step)
        gone = [one["companyId"] for one in people.shops_on(record) if not people.company_ref(one["companyId"]).get(transaction=step).exists]
        if record is None or not gone:
            return ""
        step.update(people.record_ref(uid), people.detached(record, *gone))
        return str(record.get("name") or record.get("email") or uid)

    return in_one_step(write)


def _new_code(_: Admin, company_id: str) -> str:
    """For a shop that has the code of another. Asked again it has one of its own by then."""

    def write(step: Any) -> str:
        company = people.company_of(company_id, step)
        own = shop_codes.of(company)
        if not own or shop_codes.owner_of(own, step) == company_id:
            return ""
        shop_codes.change(step, company_id, company, step)
        return people.name_of(company)

    return in_one_step(write)


def _code_back(admin: Admin, company_id: str) -> str:
    return people.name_of(people.company_of(company_id)) if companies.repair(admin, company_id, [])["repaired"] else ""


def _delete_from(collection: str) -> Callable[[Admin, str], str]:
    def one(_: Admin, item: str) -> str:
        def write(step: Any) -> str:
            ref = platform.database().collection(collection).document(item)
            found = ref.get(transaction=step).to_dict()
            points_to = str((found or {}).get("companyId") or "")
            if found is None or (points_to and "/" not in points_to and people.company_ref(points_to).get(transaction=step).exists):
                return ""
            step.delete(ref)
            return item

        return in_one_step(write)

    return one


def _erase(admin: Admin, ids: List[str], until: float) -> Round:
    """One after the other, as far as the time goes. A company that is alive is not among them."""
    done: List[str] = []
    records = 0
    for at, company_id in enumerate(ids):
        if time.monotonic() > until:
            return Round(done, ids[at:], records)
        try:
            came = companies.erase(admin, company_id, until=until)
        except PlatformError as no:
            if no.code in ("not_deleted", "no_company"):
                continue
            raise
        records += sum(came["gone"].values())
        if not came["done"]:
            return Round(done, ids[at:], records)
        done.append(company_id)
    return Round(done, [], records)


REPAIRS: Dict[str, Callable[[Admin, List[str], float], Round]] = {
    "account_without_record": _each(_write_record),
    "account_without_record.delete": _delete_accounts,
    "record_without_account": _each(_delete_record),
    "company_gone": _each(_free_person),
    "same_code": _each(_new_code),
    "code_not_in_index": _each(_code_back),
    "code_to_nowhere": _each(_delete_from("joinCodeIndex")),
    "key_to_nowhere": _each(_delete_from("keyTags")),
    "leftovers": _erase,
    "half_erased": _erase,
}


def repair(admin: Admin, what: str, ids: List[str]) -> Dict[str, Any]:
    """Repairs [what] for [ids]. Each is looked at once more first: it may have been put right in the
    meantime. The app asks again for what is ``left``."""
    run = REPAIRS.get(what)
    if run is None:
        raise PlatformError("no_repair", "This has to be put right by hand.")
    ids = [one for one in dict.fromkeys(ids) if one and "/" not in one]
    if not ids:
        return {"done": 0, "left": [], "records": 0}
    with platform.Doing(admin, f"fix.{what}", "platform", what, name=what, after={"asked": len(ids)}) as line:
        came = run(admin, ids[:500], time.monotonic() + companies.SECONDS)
        line.after = {"asked": len(ids), "done": len(came.done), **({"names": came.done[:50]} if came.done else {}), **({"records": came.records} if came.records else {})}
    return {"done": len(came.done), "left": [*came.left, *ids[500:]], "records": came.records}
