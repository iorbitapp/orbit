from __future__ import annotations

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.core.deps import get_current_user
from app.db.session import get_db
from app.modules.users.models import User
from app.modules.users.service import create_anonymous_user, delete_account

router = APIRouter(tags=["account"])


class AnonymousAccountIn(BaseModel):
    device_id: str | None = Field(default=None, max_length=128)
    consent_version: str = "consent-v1"
    consent_accepted: bool = False
    adult_confirmed: bool = False


class AnonymousAccountOut(BaseModel):
    user_id: str
    access_token: str
    account_type: str
    available: int
    held: int


@router.post("/account/anonymous", response_model=AnonymousAccountOut, status_code=201)
def create_anonymous_account(
    body: AnonymousAccountIn, db: Session = Depends(get_db)
) -> AnonymousAccountOut:
    user, account, token = create_anonymous_user(
        db,
        body.device_id,
        consent_version=body.consent_version,
        consent_accepted=body.consent_accepted,
        adult_confirmed=body.adult_confirmed,
    )
    return AnonymousAccountOut(
        user_id=str(user.user_id),
        access_token=token,
        account_type=user.account_type,
        available=account.available,
        held=account.held,
    )


@router.delete("/account", status_code=204)
def delete_my_account(
    user: User = Depends(get_current_user), db: Session = Depends(get_db)
) -> None:
    delete_account(db, user)
