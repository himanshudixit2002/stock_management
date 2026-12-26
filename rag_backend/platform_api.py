"""The control room over the web: ``/api/platform/…``, for whoever runs the platform.

What a request may do is settled by ``platform_admin.may_look`` and ``may_change`` before
anything else. What it does is in ``platform_people.py``, ``platform_companies.py`` and
``platform_checks.py``; here are only the doors, and what each takes and gives back.
"""

from __future__ import annotations

import asyncio
from datetime import timedelta
from typing import Any, Callable, Dict, List, Literal, Optional

from fastapi import APIRouter, Depends, FastAPI, HTTPException, Request
from fastapi.exception_handlers import request_validation_exception_handler
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse, Response
from pydantic import BaseModel, Field

import accounts
import log
import platform_admin as platform
import platform_checks as checks
import platform_companies as companies
import platform_people as people
import spending
from platform_admin import Admin, PlatformError, just_signed_in, may_change, may_look, signed_in

router = APIRouter(prefix="/api/platform")

Id = Field(min_length=1, max_length=128, pattern=r"^[^/]+$")
# As the app's own database client makes them.
NewId = Field(default="", pattern=r"^([A-Za-z0-9]{20})?$")
NOT_NOW = "That is not possible right now. Nothing more was changed. Try again in a moment."


async def _do(work: Callable[..., Any], *what: Any, **more: Any) -> Any:
    """Runs [work] beside the event loop. What cannot be done says why by itself (see [listen]);
    anything else is a fault, and is not shown."""
    try:
        return await asyncio.to_thread(work, *what, **more)
    except (PlatformError, accounts.AccountError, HTTPException):
        raise
    except Exception as exc:
        log.failed("platform", exc)
        raise PlatformError("unavailable", NOT_NOW, 503) from exc


def listen(app: FastAPI) -> None:
    """Puts the errors of the platform into words, wherever in a request they come up."""

    async def in_words(_: Request, exc: Exception) -> JSONResponse:
        status = getattr(exc, "status", None) or {"unavailable": 503, "none": 404}.get(getattr(exc, "code", ""), 400)
        return JSONResponse(status_code=status, content={"detail": {"error": getattr(exc, "code", ""), "message": getattr(exc, "message", "")}})

    async def not_taken(request: Request, exc: Exception) -> Response:
        assert isinstance(exc, RequestValidationError)
        if not request.url.path.startswith(router.prefix):
            return await request_validation_exception_handler(request, exc)
        fields = ", ".join(dict.fromkeys(str(one["loc"][-1]) for one in exc.errors() if one.get("loc")))
        log.note("platform_not_taken", path=request.url.path, fields=fields)
        return JSONResponse(status_code=422, content={"detail": {"error": "bad_request", "message": "Something in this form is too long, or not as it should be. Look at it once more."}})

    app.add_exception_handler(PlatformError, in_words)
    app.add_exception_handler(accounts.AccountError, in_words)
    app.add_exception_handler(RequestValidationError, not_taken)


# ---------------------------------------------------------------------------
# Who is there
# ---------------------------------------------------------------------------


@router.get("/me")
async def me(account: accounts.Account = Depends(signed_in)) -> Dict[str, Any]:
    """Whether whoever asks runs the platform, or could. Open to everybody who is signed in."""
    return await _do(platform.standing, account)


@router.post("/claim")
async def claim(account: accounts.Account = Depends(signed_in)) -> Dict[str, Any]:
    return await _do(platform.claim, account)


@router.get("/accounts")
async def all_accounts(_: Admin = Depends(may_look)) -> Dict[str, Any]:
    """Every sign-in account, in few letters: there can be thousands. And which of them own the platform."""
    every = await _do(accounts.every)
    return {"accounts": [[one.uid, one.email, one.name, one.blocked, one.verified, one.made, one.signed_in, one.seen] for one in every],
            "owners": [one.uid for one in every if platform.is_owner(one)]}


# ---------------------------------------------------------------------------
# One person
# ---------------------------------------------------------------------------


class NewPerson(BaseModel):
    name: str = Field(default="", max_length=200)
    email: str = Field(max_length=200)
    phone: str = Field(default="", max_length=60)
    company_id: str = Field(default="", max_length=128, pattern=r"^[^/]*$")
    role_id: str = Field(default=people.STAFF, max_length=128, pattern=r"^[^/]*$")


class Person(BaseModel):
    uid: str = Id


class PersonEdit(Person):
    name: Optional[str] = Field(default=None, max_length=200)
    phone: Optional[str] = Field(default=None, max_length=60)
    email: Optional[str] = Field(default=None, max_length=200)


class PersonBlock(Person):
    blocked: bool
    note: str = Field(default="", max_length=600)


class PersonPassword(Person):
    how: Literal["link", "temporary"] = "link"


class PersonIn(Person):
    company_id: str = Id


class PersonJob(PersonIn):
    role_id: str = Id


@router.post("/people/new")
async def new_person(body: NewPerson, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    return await _do(people.make, admin, body.name, body.email, body.phone, body.company_id, body.role_id)


@router.post("/people/edit")
async def edit_person(body: PersonEdit, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    return await _do(people.edit, admin, body.uid, body.name, body.phone, body.email)


@router.post("/people/block")
async def block_person(body: PersonBlock, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    await _do(people.block, admin, body.uid, body.blocked, body.note)
    return {"done": True}


@router.post("/people/sign-out")
async def sign_person_out(body: Person, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    await _do(people.sign_out, admin, body.uid)
    return {"done": True}


@router.post("/people/password")
async def person_password(body: PersonPassword, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    return await _do(people.new_password, admin, body.uid, body.how)


@router.post("/people/delete")
async def delete_person(body: Person, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    await _do(people.remove, admin, body.uid)
    return {"done": True}


@router.post("/people/put-in")
async def put_person_in(body: PersonJob, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    await _do(people.put_in, admin, body.uid, body.company_id, body.role_id)
    return {"done": True}


@router.post("/people/job")
async def person_job(body: PersonJob, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    await _do(people.change_job, admin, body.uid, body.company_id, body.role_id)
    return {"done": True}


@router.post("/people/take-out")
async def take_person_out(body: PersonIn, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    return await _do(people.take_out, admin, body.uid, body.company_id)


# ---------------------------------------------------------------------------
# One company
# ---------------------------------------------------------------------------


class Role(BaseModel):
    id: str = Field(min_length=1, max_length=64, pattern=r"^[A-Za-z0-9_-]+$")
    name: str = Field(default="", max_length=120)
    description: str = Field(default="", max_length=600)
    permissions: Dict[str, bool] = Field(default_factory=dict)
    isSystem: bool = True


class NewCompanyPlan(BaseModel):
    planId: str = Field(default="max", min_length=1, max_length=64, pattern=r"^[A-Za-z0-9_-]+$")
    afterPlanId: str = Field(default="", max_length=64)
    trialDays: int = Field(default=0, ge=0, le=3650)
    note: str = Field(default="", max_length=600)

    def saved(self) -> Dict[str, Any]:
        return {"planId": self.planId, "note": self.note, **({"afterPlanId": self.afterPlanId} if self.afterPlanId else {}),
                **({"trialEndsAt": platform.now() + timedelta(days=self.trialDays)} if self.trialDays else {})}


class NewCompany(BaseModel):
    id: str = NewId
    name: str = Field(max_length=200)
    email: str = Field(max_length=200)
    owner: str = Field(default="", max_length=200)
    phone: str = Field(default="", max_length=60)
    plan: NewCompanyPlan = Field(default_factory=NewCompanyPlan)
    settings: Dict[str, Any] = Field(default_factory=dict)
    roles: List[Role] = Field(default_factory=list, max_length=20)


class Company(BaseModel):
    company_id: str = Id


class CompanyName(Company):
    name: str = Field(max_length=200)


class CompanyCode(Company):
    off: bool = False


class CompanyRepair(Company):
    roles: List[Role] = Field(default_factory=list, max_length=20)


class CompanyErase(Company):
    accounts: bool = False


@router.post("/companies/new")
async def new_company(body: NewCompany, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    return await _do(companies.open_for, admin, body.name, body.email, body.owner, body.phone, body.plan.saved(), body.settings, [role.model_dump() for role in body.roles], body.id)


@router.post("/companies/rename")
async def rename_company(body: CompanyName, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    await _do(companies.rename, admin, body.company_id, body.name)
    return {"done": True}


@router.post("/companies/owner")
async def new_owner(body: PersonIn, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    await _do(people.make_owner, admin, body.uid, body.company_id)
    return {"done": True}


@router.post("/companies/code")
async def company_code(body: CompanyCode, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    return {"code": await _do(companies.code, admin, body.company_id, body.off)}


@router.post("/companies/repair")
async def repair_company(body: CompanyRepair, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    return await _do(companies.repair, admin, body.company_id, [role.model_dump() for role in body.roles])


@router.post("/companies/erase")
async def erase_company(body: CompanyErase, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    """``done`` is false while there is more: ask again."""
    return await _do(companies.erase, admin, body.company_id, body.accounts)


@router.post("/leave")
async def leave(body: Company, account: accounts.Account = Depends(just_signed_in)) -> Dict[str, Any]:
    """Not for super admins: an owner deletes their own shop, together with their account. ``done`` is
    false while there is more: ask again."""
    return await _do(companies.close_own, account, body.company_id)


# ---------------------------------------------------------------------------
# The platform
# ---------------------------------------------------------------------------


class NewAdmin(BaseModel):
    email: str = Field(max_length=200)
    level: Literal["full", "look"] = "full"


class AdminLevel(Person):
    level: Literal["full", "look"]


class Repair(BaseModel):
    what: str = Field(max_length=60)
    ids: List[str] = Field(max_length=5000)


@router.post("/admins/add")
async def add_admin(body: NewAdmin, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    return await _do(platform.add, admin, body.email, body.level)


@router.post("/admins/level")
async def admin_level(body: AdminLevel, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    return await _do(platform.change_level, admin, body.uid, body.level)


@router.post("/admins/remove")
async def remove_admin(body: Person, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    await _do(platform.drop, admin, body.uid)
    return {"done": True}


@router.get("/checks")
async def all_checks(_: Admin = Depends(may_look)) -> Dict[str, Any]:
    return await _do(checks.look)


@router.post("/checks/repair")
async def repair_checks(body: Repair, admin: Admin = Depends(may_change)) -> Dict[str, Any]:
    """``left`` is what there was no time for: ask again with that."""
    return await _do(checks.repair, admin, body.what, body.ids)


@router.get("/ai")
async def ai(month: str = "", _: Admin = Depends(may_look)) -> Dict[str, Any]:
    """What the AI cost in a month ("202612"; this one when none is named), and whom."""
    return await _do(spending.of_month, month)
