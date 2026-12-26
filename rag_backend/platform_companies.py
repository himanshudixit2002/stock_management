"""What the platform does for a whole company, where that touches many records at once.

Its plan, its state, its switches and its messages the app writes itself. Here is what an
app cannot do in one step, or not at all: open a company for somebody, give it another
name everywhere, put it right, and erase it with everything that belongs to it.

Erasing takes as long as there are records. It goes on for ``SECONDS`` and says how far it
came; the app asks again until nothing is left. Broken off halfway it can simply be asked
again.
"""

from __future__ import annotations

import time
from collections import Counter
from typing import Any, Container, Dict, Iterator, List, Optional, Set

import accounts
import auth
import plan_limits
import platform_admin as platform
import platform_people as people
import shop_codes
from platform_admin import Admin, PlatformError, in_one_step
from platform_people import company_of, company_ref, name_of

SECONDS = 25.0
_AT_ONCE = 400
# So many people in one transaction: each has a record, a member document and more to write.
_PEOPLE_AT_ONCE = 80


def _where(collection: str, field: str, value: Any) -> Any:
    from google.cloud.firestore_v1.base_query import FieldFilter

    return platform.database().collection(collection).where(filter=FieldFilter(field, "==", value))


def _ids(query: Any) -> Set[str]:
    return {snap.id for snap in query.select(["__name__"]).stream()}


def _parts(uids: Set[str], size: int = _PEOPLE_AT_ONCE) -> Iterator[List[str]]:
    every = sorted(uids)
    for start in range(0, len(every), size):
        yield every[start:start + size]


# ---------------------------------------------------------------------------
# A new one
# ---------------------------------------------------------------------------


def open_for(admin: Admin, name: str, email: str, owner: str = "", phone: str = "", plan: Optional[Dict[str, Any]] = None,
             settings: Optional[Dict[str, Any]] = None, roles: Optional[List[Dict[str, Any]]] = None, company_id: str = "") -> Dict[str, Any]:
    """Opens a company for somebody, who need not have an account yet.

    [settings] and [roles] are what a sign-up in the app starts with. The app sends them, so that
    there is one list of them and not two. It sends the [company_id] too: asked again after a lost
    answer, this opens no second company."""
    name = " ".join(name.split())[:120]
    if not name:
        raise PlatformError("no_name", "Give the company a name.")
    email = accounts.clean_email(email)
    account = accounts.with_email(email)
    if account is not None and account.blocked:
        raise PlatformError("blocked", "The person with this email is blocked. Let them in again first.")
    company = company_ref(company_id) if company_id else platform.database().collection("companies").document()
    there = company.get().to_dict()
    if there is not None:
        return _opened(company.id, there, account)
    if account is None:
        people._not_theirs(email)

    called = " ".join(owner.split())[:120]
    phone = phone.strip()[:40]
    fresh = account is None
    with platform.Doing(admin, "company.create", "company", company.id, name=name, after={"owner": email, "plan": (plan or {}).get("planId") or "max"}):
        account = account or accounts.make(email, called)
        uid = account.uid

        def write(step: Any) -> Any:
            if company.get(transaction=step).exists:
                return None
            record, now = people.record_of(uid, step), platform.now()
            who = called or str((record or {}).get("name") or account.name or email.split("@")[0])
            entry = {"companyId": company.id, "companyName": name, "role": "admin", "roleId": people.OWNER}
            before = people.shops_on(record)
            code = shop_codes.give(step, company.id, name, step)
            step.set(company, {
                "companyName": name, "phone": phone, "adminUid": uid, "createdAt": now, "createdBy": "platform", "permanentJoinCode": code,
                "plan": {"planId": "max", "status": "active", "note": "", **(plan or {}), "startedAt": now}, "settings": settings or {},
            })
            for role in roles or []:
                step.set(company.collection("roles").document(str(role["id"])), _as_role(role, company.id, now))
            step.set(company.collection("members").document(uid), {"uid": uid, "role": "admin", "roleId": people.OWNER, "email": email, "name": who, "joinedAt": now})
            step.set(people.record_ref(uid), {
                **(people.new_record(uid, who, email, phone) if record is None else {}), "companyMemberships": [*before, entry],
                **({} if (record or {}).get("companyId") else {"companyId": company.id, "companyName": name, "role": "admin", "roleId": people.OWNER}),
            }, merge=True)
            return code, bool(before)

        made = in_one_step(write)
    auth.forget(uid)
    if made is None:
        return _opened(company.id, company_of(company.id), accounts.of(uid))
    code, at_work = made
    return {"id": company.id, "uid": uid, "code": code, **people.way_in(account, fresh, shops=at_work)}


def _opened(company_id: str, company: Dict[str, Any], account: Optional[accounts.Account]) -> Dict[str, Any]:
    """The answer once more for a company that was opened by the same request before."""
    if account is None or company.get("createdBy") != "platform" or company.get("adminUid") != account.uid:
        raise PlatformError("id_taken", "This company is there already. Look at it before you open another one.")
    return {"id": company_id, "uid": account.uid, "code": shop_codes.of(company), **people.way_in(account, fresh=False, shops=True, since=company.get("createdAt"))}


def _as_role(role: Dict[str, Any], company_id: str, now: Any) -> Dict[str, Any]:
    return {**{key: value for key, value in role.items() if key != "id"}, "companyId": company_id, "createdAt": now, "updatedAt": now}


# ---------------------------------------------------------------------------
# Its name and its code
# ---------------------------------------------------------------------------


def rename(admin: Admin, company_id: str, name: str) -> None:
    """The name stands on everybody's own record, on the code and on every key. All of them change,
    and the company itself last: broken off before that, it is simply asked again."""
    company = company_of(company_id)
    name = " ".join(name.split())[:120]
    if not name:
        raise PlatformError("no_name", "Give the company a name.")
    if name == name_of(company):
        return

    def people_too(uids: List[str]) -> None:
        def write(step: Any) -> None:
            for uid, record in people.records_of(uids, step).items():
                listed = [{**one, "companyName": name} if one["companyId"] == company_id else one for one in people.shops_on(record)]
                step.update(people.record_ref(uid), {"companyMemberships": listed, **({"companyName": name} if record.get("companyId") == company_id else {})})

        in_one_step(write)

    for some in _parts(_ids(company_ref(company_id).collection("members")) | _ids(_where("users", "companyId", company_id))):
        people_too(some)
    named = [(ref, {"companyName": name}) for ref in shop_codes.all_of(company_id)]
    named += [(snap.reference, {"shop": name}) for snap in _where("keyTags", "companyId", company_id).stream()]
    for start in range(0, len(named), _AT_ONCE):
        batch = platform.database().batch()
        for ref, change in named[start:start + _AT_ONCE]:
            batch.update(ref, change)
        batch.commit()
    batch = platform.database().batch()
    batch.update(company_ref(company_id), {"companyName": name})
    platform.log_in(batch, admin, "company.rename", "company", company_id, name=name, before={"name": name_of(company)}, after={"name": name})
    batch.commit()


def code(admin: Admin, company_id: str, off: bool) -> str:
    """A new code to join with, or none at all."""

    def write(step: Any) -> str:
        company = company_of(company_id, step)
        made = ""
        if off:
            shop_codes.drop(step, company_id, company, step)
        elif shop_codes.of(company):
            made = shop_codes.change(step, company_id, company, step)
        else:
            made = shop_codes.give(step, company_id, str(company.get("companyName") or ""), step)
            step.update(company_ref(company_id), {"permanentJoinCode": made})
        platform.log_in(step, admin, "company.code", "company", company_id, name=name_of(company), after={"code": "none" if off else "new"})
        return made

    return in_one_step(write)


# ---------------------------------------------------------------------------
# Putting it right
# ---------------------------------------------------------------------------


def repair(admin: Admin, company_id: str, roles: List[Dict[str, Any]]) -> Dict[str, Any]:
    """Puts back what every company needs and this one lacks: the ready roles ([roles], from the
    app), its people in the list of members, one owner, its code in the index, and true counters."""
    done: List[str] = []
    company = company_of(company_id)
    done += _roles_back(company_id, roles)
    done += _people_back(company_id, company)
    done += in_one_step(lambda step: _code_back(step, company_id))
    done += in_one_step(lambda step: _counters_right(step, company_id))
    if done:
        batch = platform.database().batch()
        platform.log_in(batch, admin, "company.repair", "company", company_id, name=name_of(company), after={"repaired": ", ".join(done)})
        batch.commit()
        auth.forget(company_id=company_id)
    return {"repaired": done}


def _roles_back(company_id: str, roles: List[Dict[str, Any]]) -> List[str]:
    there = _ids(company_ref(company_id).collection("roles"))
    missing = [role for role in roles if role.get("id") and role["id"] not in there]
    if not missing:
        return []
    batch = platform.database().batch()
    for role in missing:
        batch.set(company_ref(company_id).collection("roles").document(str(role["id"])), _as_role(role, company_id, platform.now()))
    batch.commit()
    return [f"{len(missing)} jobs"]


def _people_back(company_id: str, company: Dict[str, Any]) -> List[str]:
    """Whoever has this shop open on their record belongs to its members, and so does its owner. And
    nobody but the owner is one."""
    owner = str(company.get("adminUid") or "")
    shop = company_ref(company_id)
    members = {snap.id: snap.to_dict() or {} for snap in shop.collection("members").select(["roleId"]).stream()}
    left_out = {uid for uid in _ids(_where("users", "companyId", company_id)) if uid not in members}
    if owner and owner not in members and people.record_of(owner) is not None:
        left_out.add(owner)
    second = {uid for uid, member in members.items() if member.get("roleId") == people.OWNER and uid != owner} if owner else set()

    def put(uids: List[str]) -> int:
        def write(step: Any) -> int:
            found = people.records_of(uids, step)
            for uid, record in found.items():
                role_id = people.OWNER if uid == owner else "admin" if uid in second else str(record.get("roleId") or people.STAFF)
                if uid in left_out:
                    step.set(shop.collection("members").document(uid), {"uid": uid, "role": people.field_of(role_id), "roleId": role_id,
                                                                        "email": record.get("email") or "", "name": record.get("name") or "", "joinedAt": platform.now()})
                if uid in second or uid == owner:
                    people._give(step, company_id, company, uid, str(record.get("name") or ""), record, role_id)
            return len(found)

        return in_one_step(write)

    count = sum(put(some) for some in _parts(left_out | second))
    return [f"{count} people"] if count else []


def _code_back(step: Any, company_id: str) -> List[str]:
    company = company_of(company_id, step)
    own = shop_codes.of(company)
    if not own:
        return []
    points_to = shop_codes.owner_of(own, step)
    if points_to == company_id:
        return []
    if points_to or not shop_codes.is_right(own):
        shop_codes.change(step, company_id, company, step)
    else:
        step.set(platform.database().collection("joinCodeIndex").document(own), {"companyId": company_id, "companyName": company.get("companyName") or "", "createdAt": platform.now()})
    return ["the code"]


def _counters_right(step: Any, company_id: str) -> List[str]:
    """The counters a plan's limits go by, counted by the database. One that is too high shuts a shop
    out of its own app. People have none: nothing keeps that one up, and a wrong one lets nobody in,
    or everybody."""
    from google.cloud.firestore import DELETE_FIELD

    stored = company_of(company_id, step).get("counts")
    really = {key: int(company_ref(company_id).collection(name).count().get(transaction=step)[0][0].value) for key, name in plan_limits.COUNTED_COLLECTIONS.items()}
    if not isinstance(stored, dict):
        if stored is None and not any(really.values()):
            return []
        step.update(company_ref(company_id), {"counts": really})
        return ["the counters"]
    change = {f"counts.{key}": value for key, value in really.items() if stored.get(key) != value and (value or key in stored)}
    if plan_limits.USERS in stored:
        change[f"counts.{plan_limits.USERS}"] = DELETE_FIELD
    if change:
        step.update(company_ref(company_id), change)
    return ["the counters"] if change else []


# ---------------------------------------------------------------------------
# Erasing it
# ---------------------------------------------------------------------------


def _pages(query: Any) -> Iterator[List[Any]]:
    """What [query] finds, by name only, [_AT_ONCE] at a time. Each page has to be gone before the
    next is asked for."""
    while True:
        page = list(query.select(["__name__"]).limit(_AT_ONCE).stream())
        if page:
            yield page
        if len(page) < _AT_ONCE:
            return


def _delete(page: List[Any]) -> None:
    """All of a page, or of its halves: a few records with very much in them can be too big for one step."""
    batch = platform.database().batch()
    for snap in page:
        batch.delete(snap.reference)
    try:
        batch.commit()
    except Exception as exc:
        if len(page) == 1 or type(exc).__name__ != "InvalidArgument":
            raise
        half = len(page) // 2
        _delete(page[:half])
        _delete(page[half:])


def erase(admin: Admin, company_id: str, with_accounts: bool = False, until: Optional[float] = None) -> Dict[str, Any]:
    """Deletes a company for good: every record under it, its codes, keys, notes and messages, and
    its place on everybody's own record. [with_accounts] also deletes the sign-in accounts of
    people who are in no other company. Only one that was marked as deleted before, or the
    records that one left behind.

    ``gone`` is what went this time, ``done`` whether that was all of it."""
    until, gone = until or time.monotonic() + SECONDS, Counter()
    company = company_ref(company_id).get().to_dict()
    if company is not None and company.get("status") != "deleted":
        raise PlatformError("not_deleted", "Delete the company first. Then it can be deleted forever.")
    # Not by a mark on the company, which others can write too. The line stays for good: the rules look
    # for it, and never let anybody open a company with this id again.
    line = platform.line_of(f"purge-{company_id}")
    said = line.get().to_dict()
    if said is None:
        if company is None and not list(company_ref(company_id).collections()):
            raise PlatformError("no_company", "This company does not exist any more.", 404)
        batch = platform.database().batch()
        if company is not None:
            batch.update(company_ref(company_id), {"erasing": True})
        platform.log_in(batch, admin, "company.purge", "company", company_id, line=line, name=name_of(company) if company else company_id,
                        before={"owner": (company or {}).get("adminUid") or "", "plan": ((company or {}).get("plan") or {}).get("planId") or ""},
                        after={"accounts": "deleted too" if with_accounts else "kept, but for keys"}, state="begun")
        batch.commit()
    else:
        # What was chosen at the beginning holds to the end.
        with_accounts = (said.get("after") or {}).get("accounts") == "deleted too"

    for some in _parts(_its_people(company_id)):
        gone["people"] += _let_go(admin, company_id, some, with_accounts, line)
        if time.monotonic() > until:
            return {"done": False, "gone": dict(gone)}
    for collection, field in (("joinCodeIndex", "companyId"), ("keyTags", "companyId"), ("announcements", "companyId"), ("platformDoors", "companyId")):
        for page in _pages(_where(collection, field, company_id)):
            _delete(page)
    platform.database().collection("platformNotes").document(company_id).delete()

    for below in company_ref(company_id).collections():
        # With whatever lies under its documents, also where those are gone already.
        for page in _pages(below.recursive()):
            _delete(page)
            gone[below.id] += len(page)
            if time.monotonic() > until:
                return {"done": False, "gone": dict(gone)}
    company_ref(company_id).delete()
    line.update({"state": "done"})
    auth.forget(company_id=company_id)
    return {"done": True, "gone": dict(gone)}


def close_own(account: accounts.Account, company_id: str) -> Dict[str, Any]:
    """For an owner who deletes their account: the shop goes with everything in it. The rules let an app
    delete only a part of that. Not while anybody else is in it."""
    company = company_ref(company_id).get().to_dict()
    said = platform.line_of(f"purge-{company_id}").get().to_dict() or {}
    if company is None and said.get("actorUid") == account.uid:
        return {"done": True, "gone": {}}
    if company is None or company.get("adminUid") != account.uid:
        raise PlatformError("not_yours", "Only the owner of a shop can delete it.", 403)
    if _its_people(company_id) - {account.uid}:
        raise PlatformError("not_empty", "Other people still work in this shop. Remove them under People first.")
    if company.get("status") != "deleted":
        company_ref(company_id).update({"status": "deleted", "statusNote": "", "statusChangedAt": platform.now()})
    return erase(Admin(account.uid, account.email, account.name, level=""), company_id)


def _its_people(company_id: str) -> Set[str]:
    shop = company_ref(company_id)
    return _ids(shop.collection("members")) | _ids(shop.collection("keys")) | _ids(_where("users", "companyId", company_id))


def _let_go(admin: Admin, company_id: str, uids: List[str], with_accounts: bool, line: Any) -> int:
    """These people are in the company no more, and nobody's record names it. A key opens only this
    shop, so its account goes; with [with_accounts] so do those of people who are in no other.

    What lies in the shop its owner wrote, also about people who never were there. So whose account
    goes is decided by what the sign-in says of them and by their own record, and never by the shop."""
    from google.cloud.firestore import ArrayUnion, Increment

    found = accounts.of_many(uids)
    records = people.records_of(uids)

    def goes(uid: str) -> bool:
        account, record = found.get(uid), records.get(uid)
        listed = {one["companyId"] for one in people.shops_on(record)}
        if uid == admin.uid or listed != {company_id} or platform.stays(uid, account) or (account and account.blocked):
            return False
        is_key = account.key if account else accounts.key_of(str((record or {}).get("email") or ""))
        return bool(is_key or with_accounts) and not [one for one in people.owned_by(uid) if one["id"] != company_id]

    leave = [uid for uid in uids if goes(uid)]
    names = [str(records.get(uid, {}).get("name") or (found[uid].email if uid in found else "") or uid) for uid in leave]
    # The accounts first. Broken off after that, the same people go the next time.
    if any(uid in found for uid in leave):
        accounts.remove([uid for uid in leave if uid in found])

    def write(step: Any) -> int:
        now = people.records_of(uids, step)
        kept = len(((line.get(transaction=step).to_dict() or {}).get("after") or {}).get("deleted") or [])
        for uid in uids:
            people._leave(step, company_id, uid)
            if uid in leave:
                step.delete(people.record_ref(uid))
            elif any(one["companyId"] == company_id for one in people.shops_on(now.get(uid))):
                step.update(people.record_ref(uid), people.detached(now[uid], company_id))
        step.update(line, {"after.people": Increment(len(uids)), **({"after.deleted": ArrayUnion(names[:50 - kept])} if names[:50 - kept] else {})})
        return len(uids)

    count = in_one_step(write)
    for uid in uids:
        auth.forget(uid)
    return count


def leftovers(known: Container[str]) -> List[str]:
    """Companies whose own document is gone while records still lie under it. No list shows them.
    Each is looked at once more: one that was opened since [known] was read is not among them."""
    unknown = [ref for ref in platform.database().collection("companies").list_documents(page_size=300) if ref.id not in known]
    return [ref.id for ref in unknown if not ref.get().exists]
