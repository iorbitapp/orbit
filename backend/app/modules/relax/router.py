from __future__ import annotations

import uuid
from typing import Any

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from app.core.deps import get_current_user
from app.core.errors import ApiError
from app.db.session import get_db
from app.modules.relax.service import record_session, relax_config, user_stats
from app.modules.users.models import User

router = APIRouter(tags=["relax"])


class SessionIn(BaseModel):
    pattern_id: str = Field(min_length=1, max_length=32)
    noise_id: str | None = Field(default=None, max_length=32)
    planned_sec: int = Field(ge=0)
    actual_sec: int = Field(ge=0)
    cycles: int = Field(default=0, ge=0)
    completed: bool = False
    idempotency_key: str = Field(min_length=1, max_length=160)
    client_meta: dict[str, Any] | None = None


@router.get("/relax/config")
def get_relax_config() -> dict[str, Any]:
    """公开配置：呼吸法与噪声合成参数，无需鉴权，便于冷启动缓存。"""
    return relax_config()


@router.post("/relax/sessions", status_code=201)
def create_relax_session(
    body: SessionIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    row, created = record_session(
        db,
        user.user_id,
        pattern_id=body.pattern_id,
        noise_id=body.noise_id,
        planned_sec=body.planned_sec,
        actual_sec=body.actual_sec,
        cycles=body.cycles,
        completed=body.completed,
        dedup_key=f"{user.user_id}:{body.idempotency_key}",
        client_meta=body.client_meta,
    )
    return {
        "record_id": str(row.id),
        "created": created,
        "pattern_id": row.pattern_id,
        "actual_sec": row.actual_sec,
    }


@router.get("/relax/stats")
def get_relax_stats(
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    return user_stats(db, user.user_id)
