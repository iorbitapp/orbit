from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.core.deps import get_current_user
from app.db.session import get_db
from app.modules.subscriptions import service
from app.modules.users.models import User

router = APIRouter(tags=["subscriptions"])


class GooglePlayVerifyIn(BaseModel):
    product_id: str = Field(min_length=3, max_length=64)
    purchase_token: str = Field(min_length=10, max_length=2048)


@router.get("/subscriptions/current")
def current_subscription(
    user: User = Depends(get_current_user), db: Session = Depends(get_db)
) -> dict[str, Any]:
    return service.current_subscription(db, user)


@router.post("/subscriptions/google-play/verify")
def verify_google_play(
    body: GooglePlayVerifyIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    return service.verify_google_play(
        db,
        user,
        product_id=body.product_id,
        purchase_token=body.purchase_token,
    )
