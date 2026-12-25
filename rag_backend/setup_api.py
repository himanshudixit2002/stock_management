"""The talk that sets a new shop up. Reads what an owner says; writes nothing.

What is proposed here is shown to them first, and the app saves it. See
``workspace_setup.py``.
"""

from __future__ import annotations

from typing import Dict, List, Optional, Union

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field

import auth
import workspace_setup

router = APIRouter()


class SetupPlanRequest(BaseModel):
    description: str = Field(max_length=workspace_setup.MAX_DESCRIPTION_CHARS)
    business_name: str = Field(default="", max_length=120)


class SetupDetailsModel(BaseModel):
    business_name: str = ""
    owner_name: str = ""
    phone: str = ""
    email: str = ""
    address: str = ""
    state: str = ""
    gstin: str = ""
    upi_id: str = ""


class SetupItemModel(BaseModel):
    name: str
    category: str = ""
    unit: str = ""
    price: Optional[float] = None
    cost: Optional[float] = None
    quantity: Optional[int] = None


class SetupChangeModel(BaseModel):
    """One setting and what it should be: a switch, a number, words or names."""

    id: str
    value: Union[bool, int, float, str, List[str]]


class SetupPlanResponse(BaseModel):
    business_type: str
    business_label: str = ""
    summary: str = ""
    details: SetupDetailsModel
    tax_rate: Optional[float] = None
    needs: List[str]
    unsure: List[str]
    categories: List[str]
    units: List[str]
    sizes: List[str]
    locations: List[str]
    brands: List[str]
    items: List[SetupItemModel]
    settings: List[SetupChangeModel] = Field(default_factory=list)


@router.post("/api/setup/plan", response_model=SetupPlanResponse)
async def plan_workspace_setup(
    request: SetupPlanRequest,
    # Only the people who may save workspace settings can act on a proposal, so
    # nobody else spends a model call asking for one.
    company_id: str = Depends(auth.require_permission("canManageCompanySettings")),
):
    """Propose how the app should be set up for this business. Writes nothing."""
    auth.rate_limit(company_id)
    try:
        return await workspace_setup.plan(request.description, request.business_name)
    except workspace_setup.SetupError as exc:
        raise HTTPException(
            status_code=exc.status_code,
            detail={"error": exc.code, "message": exc.message},
        ) from exc


class SetupChatTurn(BaseModel):
    mine: bool = False
    text: str = Field(default="", max_length=1000)


class SetupChatRequest(BaseModel):
    message: str = Field(max_length=workspace_setup.MAX_MESSAGE_CHARS)
    asking: Optional[str] = Field(default=None, max_length=60)
    on: List[str] = Field(default_factory=list, max_length=60)
    settings: Dict[str, str] = Field(default_factory=dict)
    history: List[SetupChatTurn] = Field(default_factory=list, max_length=12)


class SetupChatResponse(BaseModel):
    reply: str = ""
    answer: Optional[Union[bool, int, float, str, List[str]]] = None
    changes: List[SetupChangeModel]
    # With a number that was not found in their words. The app asks before it saves.
    maybe: List[SetupChangeModel] = Field(default_factory=list)
    # They have none of what was asked for: no brands, no GST number.
    none: bool = False
    show: List[str]


@router.post("/api/setup/chat", response_model=SetupChatResponse)
async def setup_chat(
    request: SetupChatRequest,
    company_id: str = Depends(auth.require_permission("canManageCompanySettings")),
):
    """What an owner meant by a line in the setup talk. Writes nothing."""
    auth.rate_limit(company_id)
    try:
        return await workspace_setup.chat(
            request.message,
            asking=request.asking or "",
            on=request.on,
            settings=request.settings,
            history=[turn.model_dump() for turn in request.history],
        )
    except workspace_setup.SetupError as exc:
        raise HTTPException(
            status_code=exc.status_code,
            detail={"error": exc.code, "message": exc.message},
        ) from exc
