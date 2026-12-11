from __future__ import annotations

import uuid
from typing import Any

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.core.deps import get_current_user
from app.db.session import get_db
from app.modules.users import identity_service as service
from app.modules.users.models import User

router = APIRouter(tags=["identity"])


class PhoneIn(BaseModel):
    phone: str = Field(min_length=6, max_length=24)


class PhoneLoginIn(BaseModel):
    request_id: uuid.UUID
    code: str = Field(pattern=r"^\d{6}$")
    device_id: str | None = Field(default=None, max_length=128)
    consent_version: str = "consent-v1"
    consent_accepted: bool = False
    adult_confirmed: bool = False


class PhoneBindIn(BaseModel):
    request_id: uuid.UUID
    code: str = Field(pattern=r"^\d{6}$")


class RealNameIn(BaseModel):
    name: str = Field(min_length=2, max_length=32)
    id_number: str = Field(min_length=4, max_length=64)
    consent_accepted: bool = False


@router.post("/auth/phone/code", status_code=201)
def request_login_code(body: PhoneIn, db: Session = Depends(get_db)) -> dict[str, Any]:
    return service.request_sms_code(db, body.phone, purpose="login")


@router.post("/account/phone/code", status_code=201)
def request_bind_code(
    body: PhoneIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    return service.request_sms_code(db, body.phone, purpose="bind")


@router.post("/auth/phone/login")
def login_with_phone(
    body: PhoneLoginIn, db: Session = Depends(get_db)
) -> dict[str, Any]:
    user, account, token, created = service.login_with_phone(
        db,
        request_id=body.request_id,
        code=body.code,
        device_id=body.device_id,
        consent_version=body.consent_version,
        consent_accepted=body.consent_accepted,
        adult_confirmed=body.adult_confirmed,
    )
    return {
        "user_id": str(user.user_id),
        "access_token": token,
        "account_type": user.account_type,
        "available": account.available,
        "held": account.held,
        "created": created,
    }


@router.post("/account/phone/bind")
def bind_phone(
    body: PhoneBindIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    service.bind_phone(db, user, request_id=body.request_id, code=body.code)
    return service.account_profile(db, user)


@router.get("/account")
def get_account_profile(
    user: User = Depends(get_current_user), db: Session = Depends(get_db)
) -> dict[str, Any]:
    return service.account_profile(db, user)


@router.post("/account/real-name", status_code=201)
def verify_real_name(
    body: RealNameIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    row = service.verify_real_name(
        db,
        user,
        name=body.name,
        id_number=body.id_number,
        consent_accepted=body.consent_accepted,
    )
    return service.real_name_view(row)


@router.get("/account/real-name")
def get_real_name(
    user: User = Depends(get_current_user), db: Session = Depends(get_db)
) -> dict[str, Any]:
    return service.real_name_view(service.latest_real_name(db, user.user_id))
