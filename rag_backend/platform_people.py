"""What the platform does for one person: a new password, another job, a block, an account.

What somebody may do lies in three places, as in the app (``people_service.dart``): the
member document of the shop, which the rules trust; their own record, which the rules read
at every step; and the list of shops on that record. Each change here writes all of them in
one step, together with the line in the platform's log and one in the shop's own log, so
that its owner sees what support did.

Who is in a shop says its member document. The list on somebody's own record they write
themselves, so it is a wish and no proof: it is kept in order here, and never believed.
"""

from __future__ import annotations

import re
from datetime import datetime
from typing import Any, Dict, List, Optional, Sequence, Tuple

import accounts
import auth
import plan_limits
import platform_admin as platform
import shop_codes
from platform_admin import Admin, PlatformError, in_one_step

SUPPORT = "SmartShelfKart support"
OWNER, STAFF = "owner", "staff"
# The roles every shop has, and what stands on an account for each.
READY = {"owner": "Owner", "admin": "Admin", "manager": "Manager", "staff": "Staff", "viewer": "Viewer"}
_FIELD = {"owner": "admin", "admin": "admin", "manager": "manager", "viewer": "viewer"}
# What the database takes for the name of a record.
_ID = re.compile(r"^(?!\.{1,2}$)(?!__.*__$)[^/]{1,128}$")


def field_of(role_id: str) -> str:
    """As ``RoleModel.userRoleFieldForRoleId``: a role a shop made for itself is staff."""
    return _FIELD.get(role_id, "staff")


# ---------------------------------------------------------------------------
# What is known
# ---------------------------------------------------------------------------


def record_ref(uid: str) -> Any:
    return platform.database().collection("users").document(uid)


def company_ref(company_id: str) -> Any:
    return platform.database().collection("companies").document(company_id)


def record_of(uid: str, step: Any = None) -> Optional[Dict[str, Any]]:
    return record_ref(uid).get(transaction=step).to_dict()


def records_of(uids: Sequence[str], step: Any = None) -> Dict[str, Dict[str, Any]]:
    """The records of those of [uids] who have one."""
    found = platform.database().get_all([record_ref(uid) for uid in uids], transaction=step)
    return {snap.id: snap.to_dict() or {} for snap in found if snap.exists}


def member_of(company_id: str, uid: str, step: Any = None) -> Optional[Dict[str, Any]]:
    """What the shop says of somebody, or None when they are not in it."""
    return company_ref(company_id).collection("members").document(uid).get(transaction=step).to_dict()


def company_of(company_id: str, step: Any = None) -> Dict[str, Any]:
    found = company_ref(company_id).get(transaction=step).to_dict() if company_id else None
    if found is None:
        raise PlatformError("no_company", "This company does not exist any more.", 404)
    return found


def name_of(company: Dict[str, Any]) -> str:
    return str(company.get("companyName") or "").strip() or "Unnamed business"


def shops_on(record: Optional[Dict[str, Any]]) -> List[Dict[str, Any]]:
    """The shops on somebody's own record, the open one among them."""
    record = record or {}

    def right(company_id: Any) -> bool:
        return isinstance(company_id, str) and bool(_ID.match(company_id))

    said = record.get("companyMemberships")
    listed = [dict(one) for one in (said if isinstance(said, list) else []) if isinstance(one, dict) and right(one.get("companyId"))]
    here = record.get("companyId")
    if right(here) and all(one["companyId"] != here for one in listed):
        listed.append({"companyId": here, "companyName": record.get("companyName") or "", "role": record.get("role") or "staff", "roleId": record.get("roleId") or ""})
    return listed


def _person(uid: str) -> Tuple[Optional[accounts.Account], Optional[Dict[str, Any]], str]:
    """The account and the record of somebody, one of which may be missing, and what they are called."""
    account, record = accounts.of(uid), record_of(uid)
    if account is None and record is None:
        raise PlatformError("no_person", "This person does not exist any more.", 404)
    name = str((record or {}).get("name") or (account.name if account else "") or (account.email if account else "") or (record or {}).get("email") or "")
    return account, record, name


def _not_an_admin(admin: Admin, uid: str, account: Optional[accounts.Account], what: str) -> None:
    if uid == admin.uid:
        raise PlatformError("yourself", f"You cannot {what} yourself.")
    if platform.is_owner(account):
        raise PlatformError("is_owner", "The platform belongs to this person. The server says so.")
    if platform.is_admin(uid):
        raise PlatformError("is_admin", f"This person runs the platform with you. Take that away first, under Settings. Then you can {what} them.")


def _not_theirs(email: str) -> None:
    """The email of an owner of the platform goes to nobody: whoever has it can claim the platform."""
    if email in platform.owners():
        raise PlatformError("is_owner", "The platform belongs to whoever has this email. They sign up with it themselves.")


def owned_by(uid: str) -> List[Dict[str, Any]]:
    from google.cloud.firestore_v1.base_query import FieldFilter

    query = platform.database().collection("companies").where(filter=FieldFilter("adminUid", "==", uid))
    return [{"id": snap.id, **(snap.to_dict() or {})} for snap in query.stream()]


def tell_shop(writer: Any, company_id: str, action: str, uid: str, name: str, changes: Optional[Dict[str, Any]] = None) -> None:
    """A line in the shop's own log, which its owner reads."""
    writer.set(company_ref(company_id).collection("auditLogs").document(), {
        "action": action, "entityType": "Person", "entityId": uid, "entityName": name, "userId": "platform", "userName": SUPPORT,
        "changes": changes or {}, "timestamp": platform.now(),
    })


# ---------------------------------------------------------------------------
# Themselves
# ---------------------------------------------------------------------------


def edit(admin: Admin, uid: str, name: Optional[str] = None, phone: Optional[str] = None, email: Optional[str] = None) -> Dict[str, Any]:
    """Another name, phone or email. The name stands in every shop they are in, so it changes there too."""
    account, record, was = _person(uid)
    before: Dict[str, Any] = {}
    after: Dict[str, Any] = {}
    for_account: Dict[str, Any] = {}

    def on_record(key: str) -> str:
        return str((record or {}).get(key) or "")

    if name is not None:
        name = " ".join(name.split())[:120]
        if not name:
            raise PlatformError("no_name", "Write a name.")
        if name != (on_record("name") if record is not None else account.name if account else ""):
            before["name"], after["name"], for_account["display_name"] = was, name, name
    if phone is not None:
        phone = phone.strip()[:40]
        if phone != on_record("phone"):
            before["phone"], after["phone"] = on_record("phone"), phone
    if email is not None:
        if account is None:
            raise PlatformError("no_account", "They have no sign-in account, so there is no email to change.")
        if account.key:
            raise PlatformError("has_key", "They come in with a key and have no email.")
        email = accounts.clean_email(email)
        if email != account.email.lower():
            if platform.is_named(account):
                raise PlatformError("is_owner", "The server knows the owner of the platform by this email, so it stays.")
            if uid != admin.uid and platform.is_admin(uid):
                raise PlatformError("is_admin", "This person runs the platform with you, so their email stays. Take that away first, under Settings.")
            _not_theirs(email)
            for_account.update(email=email, email_verified=False)
        # The record is looked at too: a change that broke off halfway is finished by doing it again.
        if for_account.get("email") or (record is not None and email != on_record("email").lower()):
            before["email"], after["email"] = account.email if for_account.get("email") else on_record("email"), email
    if not after:
        return {"changed": False}

    def write(step: Any) -> None:
        now = record_of(uid, step)
        if now is None:
            return
        shops = [one["companyId"] for one in shops_on(now)]
        number = account.key if account else ""
        seen = {key: after[key] for key in ("name", "email") if key in after}
        members = [ref for ref in (company_ref(one).collection("members").document(uid) for one in shops) if seen and ref.get(transaction=step).exists]
        named = [platform.database().collection("keyTags").document(number), *(company_ref(one).collection("keys").document(uid) for one in shops)] if number and "name" in after else []
        named = [ref for ref in named if ref.get(transaction=step).exists]
        step.update(record_ref(uid), after)
        for ref in members:
            step.update(ref, seen)
        for ref in named:
            step.update(ref, {"name": after["name"]})

    with platform.Doing(admin, "person.edit", "person", uid, name=was, before=before, after=after):
        # The account first: it says no when the email is somebody else's.
        if account is not None and for_account:
            accounts.change(uid, **for_account)
        in_one_step(write)
    return {"changed": True, **after}


def block(admin: Admin, uid: str, on: bool, note: str = "") -> None:
    """Keeps somebody out, at once: the record is what the database's rules look at, and the
    account is what the sign-in page looks at. Or lets them in again."""
    account, record, name = _person(uid)
    _not_an_admin(admin, uid, account, "block")
    note = " ".join(note.split())[:300]
    with platform.Doing(admin, "person.block" if on else "person.unblock", "person", uid, name=name, after={"note": note} if note else None):
        if account is not None:
            accounts.change(uid, disabled=on)
            if on:
                accounts.sign_out(uid)
        from google.cloud.firestore import DELETE_FIELD

        if on:
            # One without a record gets one: the rules ask it, and a pass from before is good for a while.
            fresh = {} if record is not None or account is None else new_record(uid, name, account.email)
            record_ref(uid).set({**fresh, "blocked": True, "blockedNote": note, "blockedAt": platform.now(), "blockedBy": admin.uid}, merge=True)
        elif record is not None:
            record_ref(uid).update({key: DELETE_FIELD for key in ("blocked", "blockedNote", "blockedAt", "blockedBy")})
    auth.forget(uid)


def _out_everywhere(uid: str, record: Optional[Dict[str, Any]]) -> None:
    accounts.sign_out(uid)
    if record is not None:
        # An app that is open watches this, and does not wait for its pass to run out.
        record_ref(uid).update({"signedOutAt": platform.now()})


def sign_out(admin: Admin, uid: str) -> None:
    """Every phone and computer of theirs asks for the password again."""
    account, record, name = _person(uid)
    if account is None:
        raise PlatformError("no_account", "They have no sign-in account.")
    with platform.Doing(admin, "person.signout", "person", uid, name=name):
        _out_everywhere(uid, record)


def new_password(admin: Admin, uid: str, how: str) -> Dict[str, Any]:
    """``link``: a page where they choose one. ``temporary``: one that is made up here and shown
    once. For a key both are new digits, which its owner can read on their People page too."""
    account, record, name = _person(uid)
    if account is None:
        raise PlatformError("no_account", "They have no sign-in account.")
    if uid != admin.uid and platform.stays(uid, account):
        raise PlatformError("is_admin", "This person runs the platform with you, so they choose their own password.")
    with platform.Doing(admin, "person.password", "person", uid, name=name, after={"how": "digits" if account.key else how}):
        if account.key:
            digits = accounts.new_digits()
            accounts.change(uid, password=accounts.key_password(account.key, digits))
            for shop in shops_on(record):
                key = company_ref(shop["companyId"]).collection("keys").document(uid)
                if key.get().exists:
                    from google.cloud.firestore import DELETE_FIELD

                    batch = platform.database().batch()
                    batch.update(key, {"digits": digits, "nextDigits": DELETE_FIELD, "changedAt": platform.now()})
                    tell_shop(batch, shop["companyId"], "digits_updated", uid, name)
                    batch.commit()
            _out_everywhere(uid, record)
            return {"digits": digits, "number": account.key}
        if how == "temporary":
            password = accounts.new_password()
            accounts.change(uid, password=password)
            _out_everywhere(uid, record)
            return {"password": password}
        return {"link": accounts.password_link(account.email)}


def way_in(account: accounts.Account, fresh: bool, shops: bool, since: Optional[datetime] = None) -> Dict[str, str]:
    """How somebody comes in for whom an account was made or found: ``account`` says which, and
    ``link`` is a page on which they choose a password. It is "" when it could not be made just now;
    everything else is done by then, and "New password" makes one.

    Anybody can have signed up with an email that nobody proved. While such an account is at work in
    no shop ([shops]) it gets another password here, so that only whoever opens the link comes in.
    Asked once more, [since] says when that was, and there is a new link."""
    if since is not None and account.good_from and account.good_from + 1000 >= since.timestamp() * 1000:
        return {"account": "new" if account.seen is None else "new_password", "link": accounts.try_link(account.email)}
    if not fresh and not account.verified and not shops and not platform.stays(account.uid, account):
        accounts.change(account.uid, password=accounts.new_password())
        accounts.sign_out(account.uid)
        return {"account": "new" if account.seen is None else "new_password", "link": accounts.try_link(account.email)}
    if fresh or account.seen is None:
        return {"account": "new", "link": accounts.try_link(account.email)}
    return {"account": "known", "link": ""}


def make(admin: Admin, name: str, email: str, phone: str = "", company_id: str = "", role_id: str = STAFF) -> Dict[str, Any]:
    """An account for somebody, in a company or in none. Gives a link on which they choose a password.

    One that has lost its record in the database gets a new one, and is not a second account."""
    name, email = " ".join(name.split())[:120], accounts.clean_email(email)
    if company_id:
        # Before anything is made: is there a place for them?
        _place_in(company_id, company_of(company_id), role_id)
    account = accounts.with_email(email)
    if account is None:
        _not_theirs(email)
    elif record_of(account.uid) is not None:
        raise PlatformError("email_taken", "This email already has an account. Open that person and put them into the company.")
    elif platform.stays(account.uid, account):
        raise PlatformError("is_admin", "This person runs the platform. They sign in and choose their password themselves.")
    fresh = account is None
    with platform.Doing(admin, "person.create", "person", email, name=name or email, company=company_id) as line:
        account = account or accounts.make(email, name)
        line.target, line.after = account.uid, {"email": email, **({"role": role_id} if company_id else {})}
        record_ref(account.uid).set(new_record(account.uid, name or account.name or email.split("@")[0], email, phone.strip()[:40]), merge=True)
    if company_id:
        put_in(admin, account.uid, company_id, role_id)
    return {"uid": account.uid, **way_in(account, fresh, shops=False)}


def new_record(uid: str, name: str, email: str, phone: str = "", made: Optional[datetime] = None) -> Dict[str, Any]:
    """Somebody in no shop, as the app writes them down (``UserModel.toMap``)."""
    return {"uid": uid, "name": name, "email": email, "phone": phone, "role": "staff", "roleId": STAFF, "companyId": "", "companyName": "",
            "createdAt": made or platform.now(), "permissions": {}, "companyMemberships": []}


def remove(admin: Admin, uid: str) -> None:
    """Deletes somebody for good: the account, the record, and their place in every shop.
    What they wrote in a shop, its bills for example, stays there with their name."""
    account, record, name = _person(uid)
    _not_an_admin(admin, uid, account, "delete")
    owned = [name_of(one) for one in owned_by(uid)]
    if owned:
        raise PlatformError("owns_company", f"They own {_and(owned)}. Give it to somebody else first, or delete it.")

    def write(step: Any) -> None:
        shops = [one["companyId"] for one in shops_on(record_of(uid, step))]
        there = [one for one in shops if member_of(one, uid, step) is not None]
        for one in shops:
            _leave(step, one, uid)
        for one in there:
            tell_shop(step, one, "person_removed", uid, name)
        if account is not None and account.key:
            step.delete(platform.database().collection("keyTags").document(account.key))
        step.delete(platform.database().collection("platformNotes").document(uid))
        step.delete(record_ref(uid))

    with platform.Doing(admin, "person.delete", "person", uid, name=name, before={"email": (account.email if account else "") or (record or {}).get("email") or ""}):
        # The account first: without it nobody comes back in while the rest goes.
        if account is not None:
            accounts.remove([uid])
        in_one_step(write)
    auth.forget(uid)


def _and(names: List[str]) -> str:
    return names[0] if len(names) == 1 else f"{', '.join(names[:-1])} and {names[-1]}"


# ---------------------------------------------------------------------------
# In a company
# ---------------------------------------------------------------------------


def _known_role(company_id: str, role_id: str) -> str:
    """The name of a role this shop has. Not the owner's: a shop has one owner."""
    if role_id == OWNER:
        raise PlatformError("bad_role", "To make somebody the owner, use Make them the owner.")
    if role_id in READY:
        return READY[role_id]
    role = company_ref(company_id).collection("roles").document(role_id).get().to_dict() if role_id and "/" not in role_id else None
    if role is None or role_id.startswith("p_"):
        raise PlatformError("bad_role", "This company does not have that job any more.")
    return str(role.get("name") or role_id)


def _entry(company_id: str, company: Dict[str, Any], role_id: str) -> Dict[str, Any]:
    return {"companyId": company_id, "companyName": name_of(company), "role": field_of(role_id), "roleId": role_id}


def _with_shop(record: Dict[str, Any], entry: Dict[str, Any]) -> List[Dict[str, Any]]:
    others = [one for one in shops_on(record) if one["companyId"] != entry["companyId"]]
    return [*others, entry]


def _own_rights_go(record: Dict[str, Any], company_id: str) -> Dict[str, Any]:
    """Special rights this shop had set were for the job before."""
    scope = str(record.get("permissionsCompanyId") or "")
    theirs = scope == company_id or (not scope and len(shops_on(record)) <= 1)
    return {"permissions": {}} if theirs and record.get("permissions") else {}


def _place_in(company_id: str, company: Dict[str, Any], role_id: str, step: Any = None) -> str:
    """The name of the job somebody new would have there. Raises when there is no place for them."""
    role = _known_role(company_id, role_id)
    if company.get("status") == "deleted":
        raise PlatformError("deleted", f"{name_of(company)} was deleted. Bring it back first.")
    limit, plan = plan_limits.effective_limit(platform.database(), company, plan_limits.USERS)
    if limit is not None and int(company_ref(company_id).collection("members").count().get(transaction=step)[0][0].value) >= limit:
        raise PlatformError("plan_full", f"{name_of(company)} is full: {plan or 'it'} has room for {limit}. Give it more room first, on its page under Features.")
    return role


def put_in(admin: Admin, uid: str, company_id: str, role_id: str) -> None:
    """Into a company, with a job. It opens at once for somebody who had none."""
    account, _, name = _person(uid)
    if account is not None and account.key:
        raise PlatformError("has_key", "A key belongs to one shop. Its owner can give this person a key of their own.")

    def write(step: Any) -> None:
        company, record = company_of(company_id, step), record_of(uid, step)
        if member_of(company_id, uid, step) is not None:
            raise PlatformError("in_already", f"They are in {name_of(company)} already.")
        role = _place_in(company_id, company, role_id, step)
        fresh = {} if record is not None or account is None else new_record(uid, name, account.email)
        entry = _entry(company_id, company, role_id)
        step.set(company_ref(company_id).collection("members").document(uid),
                 {"uid": uid, "role": entry["role"], "roleId": role_id, "email": (account.email if account else (record or {}).get("email")) or "", "name": name, "joinedAt": platform.now()})
        step.delete(company_ref(company_id).collection("removedMembers").document(uid))
        # Only what changes: a block that came in between stays.
        step.set(record_ref(uid), {
            **fresh, "companyMemberships": _with_shop(record or {}, entry),
            **({} if (record or {}).get("companyId") else {"companyId": company_id, "companyName": entry["companyName"], "role": entry["role"], "roleId": role_id}),
        }, merge=True)
        tell_shop(step, company_id, "person_joined", uid, name, {"role": role})
        platform.log_in(step, admin, "person.add", "person", uid, name=name, company=company_id, after={"company": entry["companyName"], "role": role})

    in_one_step(write)
    auth.forget(uid)


def change_job(admin: Admin, uid: str, company_id: str, role_id: str) -> None:
    _, _, name = _person(uid)
    role = _known_role(company_id, role_id)

    def write(step: Any) -> None:
        company, record = company_of(company_id, step), record_of(uid, step)
        if company.get("adminUid") == uid:
            raise PlatformError("is_owner", f"They own {name_of(company)}. Make somebody else the owner first.")
        was = _job_in(company_id, uid, record, step)
        if was is None:
            raise PlatformError("not_in", f"They are not in {name_of(company)} any more.")
        _give(step, company_id, company, uid, name, record, role_id)
        tell_shop(step, company_id, "role_updated", uid, name, {"role": role})
        platform.log_in(step, admin, "person.role", "person", uid, name=name, company=company_id, before={"role": was}, after={"company": name_of(company), "role": role_id})

    in_one_step(write)
    auth.forget(uid)


def _job_in(company_id: str, uid: str, record: Optional[Dict[str, Any]], step: Any = None) -> Optional[str]:
    """The role somebody has there, "" when it has no name, None when they are not in it. Which shop is
    open on their record the rules look after, so that counts too; the list beside it does not."""
    member = member_of(company_id, uid, step)
    if member is None and (record or {}).get("companyId") == company_id:
        member = record
    return None if member is None else str(member.get("roleId") or member.get("role") or "")


def _give(writer: Any, company_id: str, company: Dict[str, Any], uid: str, name: str, record: Optional[Dict[str, Any]], role_id: str) -> None:
    entry = _entry(company_id, company, role_id)
    writer.set(company_ref(company_id).collection("members").document(uid),
               {"uid": uid, "role": entry["role"], "roleId": role_id, "email": (record or {}).get("email") or "", "name": name}, merge=True)
    # A role that was made for this one person belonged to the job before.
    writer.delete(company_ref(company_id).collection("roles").document(f"p_{uid}"))
    if record is None:
        return
    here = record.get("companyId") == company_id
    writer.update(record_ref(uid), {
        "companyMemberships": _with_shop(record, entry), **_own_rights_go(record, company_id),
        **({"role": entry["role"], "roleId": role_id} if here else {}),
    })


def take_out(admin: Admin, uid: str, company_id: str) -> Dict[str, Any]:
    """Out of one company, and only out of that. The shop gets a new code, as in the app: they
    know the old one. Whoever came in with a key loses the key, and with it the account.

    Somebody the company does not know, or whose company is gone, only has it taken off their list."""
    account, record, name = _person(uid)
    company = company_ref(company_id).get().to_dict() or {}
    if company.get("adminUid") == uid:
        raise PlatformError("is_owner", f"They own {name_of(company)}. Make somebody else the owner first.")
    known = bool(company) and _job_in(company_id, uid, record) is not None
    listed = {one["companyId"] for one in shops_on(record)}
    if not known and company_id not in listed:
        raise PlatformError("not_in", "They are not in this company any more.")
    # A key opens one shop. It is this one unless their record names another.
    number = account.key if account else accounts.key_of(str((record or {}).get("email") or ""))
    key = number if known and not listed - {company_id} else ""

    def write(step: Any) -> str:
        now = record_of(uid, step)
        code = shop_codes.change(step, company_id, company_of(company_id, step), step) if known else ""
        if known:
            _leave(step, company_id, uid)
            tell_shop(step, company_id, "person_removed", uid, name)
            if not key:
                step.set(company_ref(company_id).collection("removedMembers").document(uid),
                         {"uid": uid, "name": name, "email": (now or {}).get("email") or "", "removedBy": "platform", "removedAt": platform.now()})
        if key:
            step.delete(platform.database().collection("keyTags").document(key))
            step.delete(record_ref(uid))
        elif now is not None:
            step.update(record_ref(uid), detached(now, company_id))
        return code

    with platform.Doing(admin, "person.remove", "person", uid, name=name, company=company_id,
                        after={"company": name_of(company) if company else company_id, **({} if known else {"onlyOnTheirList": True})}):
        if key and account is not None:
            accounts.remove([uid])
        code = in_one_step(write)
    auth.forget(uid)
    return {"code": code, "account_gone": bool(key)}


def _leave(writer: Any, company_id: str, uid: str) -> None:
    shop = company_ref(company_id)
    writer.delete(shop.collection("members").document(uid))
    writer.delete(shop.collection("keys").document(uid))
    writer.delete(shop.collection("roles").document(f"p_{uid}"))


def detached(record: Dict[str, Any], *company_ids: str) -> Dict[str, Any]:
    """Somebody's record without these shops. As ``MembershipAccess.detachFields``: they are then in
    none, and choose another themselves."""
    left = {"companyMemberships": [one for one in shops_on(record) if one["companyId"] not in company_ids]}
    if record.get("companyId") not in company_ids:
        return left
    return {**left, "companyId": "", "companyName": "", "role": "staff", "roleId": "", "permissions": {}}


def make_owner(admin: Admin, uid: str, company_id: str) -> None:
    """Hands a company over. The one who had it stays in it as an admin."""
    account, _, name = _person(uid)
    if account is None:
        raise PlatformError("no_account", "An owner needs an account to sign in with.")
    if account.key:
        raise PlatformError("has_key", "An owner needs an account with an email. This person comes in with a key.")
    if account.blocked:
        raise PlatformError("blocked", "This person is blocked. Let them in again first.")

    def write(step: Any) -> str:
        company = company_of(company_id, step)
        before = str(company.get("adminUid") or "")
        if before == uid:
            return ""
        record = record_of(uid, step)
        if record is None:
            raise PlatformError("no_account", "An owner needs an account to sign in with.")
        if member_of(company_id, uid, step) is None:
            raise PlatformError("not_in", f"Put them into {name_of(company)} first.")
        old = record_of(before, step) if _ID.match(before) else None
        stays_in = old is not None and _job_in(company_id, before, old, step) is not None
        step.update(company_ref(company_id), {"adminUid": uid})
        _give(step, company_id, company, uid, name, record, OWNER)
        if stays_in:
            _give(step, company_id, company, before, str((old or {}).get("name") or (old or {}).get("email") or ""), old, "admin")
        tell_shop(step, company_id, "owner_changed", uid, name)
        platform.log_in(step, admin, "company.owner", "company", company_id, name=name_of(company),
                        before={"owner": str((old or {}).get("name") or (old or {}).get("email") or before)}, after={"owner": name, "ownerUid": uid})
        return before

    before = in_one_step(write)
    auth.forget(uid)
    auth.forget(before)
