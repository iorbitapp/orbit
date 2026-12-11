from __future__ import annotations

import uuid
import secrets
from typing import Any

from fastapi import APIRouter, Depends, Header
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.deps import get_current_user
from app.core.errors import ApiError
from app.db.session import get_db
from app.modules.appeals import service
from app.modules.users.models import User

router = APIRouter(tags=["appeals"])


class AppealIn(BaseModel):
    reason: str = Field(min_length=1, max_length=32)
    note: str | None = Field(default=None, max_length=500)
    appeal_key: str = Field(min_length=8, max_length=128)


class ResolveIn(BaseModel):
    decision: str
    note: str = Field(min_length=1, max_length=200)


def require_admin(
    x_admin_token: str | None = Header(default=None),
    x_admin_actor: str | None = Header(default=None, max_length=64),
) -> str:
    settings = get_settings()
    if not x_admin_token or not secrets.compare_digest(x_admin_token, settings.admin_token):
        raise ApiError("AUTH_DENIED", 403, "无复核权限")
    if settings.environment == "production" and not x_admin_actor:
        raise ApiError("ADMIN_ACTOR_REQUIRED", 400, "请提供复核操作者标识")
    return x_admin_actor or "local-operator"


@router.post("/events/{event_id}/appeals", status_code=201)
def submit_appeal(
    event_id: uuid.UUID,
    body: AppealIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    appeal = service.create_appeal(
        db, user, event_id, reason=body.reason, note=body.note, appeal_key=body.appeal_key
    )
    return service.appeal_view(appeal)


@router.get("/appeals/{appeal_id}")
def get_appeal(
    appeal_id: uuid.UUID,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    return service.appeal_view(service.get_appeal(db, user, appeal_id))


@router.post("/appeals/{appeal_id}/resolve")
def resolve_appeal(
    appeal_id: uuid.UUID,
    body: ResolveIn,
    reviewer: str = Depends(require_admin),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    return service.appeal_view(
        service.resolve_appeal(
            db, appeal_id, decision=body.decision, note=body.note, reviewer=reviewer
        )
    )
