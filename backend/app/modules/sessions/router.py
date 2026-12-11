from __future__ import annotations

import uuid
from datetime import datetime
from typing import Any

from fastapi import APIRouter, Depends, Query
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.deps import get_current_user
from app.db.session import get_db
from app.modules.sessions import events as event_service
from app.modules.sessions import service as session_service
from app.modules.sessions.models import FocusSession
from app.modules.settlement.service import settle_session
from app.modules.users.models import User

router = APIRouter(tags=["sessions"])


class SessionCreateIn(BaseModel):
    mode: str
    duration_sec: int = Field(ge=60, le=4 * 3600)
    hold_amount: int = Field(gt=0)
    target_apps: list[str] = Field(default_factory=list)
    whitelist_apps: list[str] = Field(default_factory=list)
    rule_version: str | None = None
    idempotency_key: str = Field(min_length=8, max_length=128)
    title: str | None = Field(default=None, max_length=64)


class EventIn(BaseModel):
    event_id: uuid.UUID
    category: str
    app_token: str
    start_at: datetime
    end_at: datetime
    source: str = "usage_stats"
    quality: str = "normal"
    confidence: float = 1.0


class EventBatchIn(BaseModel):
    batch_id: str | None = None
    events: list[EventIn] = Field(default_factory=list)


class SettleIn(BaseModel):
    idempotency_key: str = Field(min_length=8, max_length=128)
    exit_requested: bool = False
    protected_reason: str | None = None


class ProtectIn(BaseModel):
    reason: str = Field(min_length=3, max_length=48)


@router.post("/sessions", status_code=201)
def create_session(
    body: SessionCreateIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    session = session_service.create_session(
        db,
        user,
        mode=body.mode,
        duration_sec=body.duration_sec,
        hold_amount=body.hold_amount,
        target_apps=body.target_apps,
        whitelist_apps=body.whitelist_apps,
        rule_version=body.rule_version,
        idempotency_key=body.idempotency_key,
        title=body.title,
    )
    return session_service.session_view(session)


@router.get("/sessions")
def list_sessions(
    page: int = Query(default=1, ge=1),
    page_size: int = Query(default=20, ge=1, le=100),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    rows = db.execute(
        select(FocusSession)
        .where(FocusSession.user_id == user.user_id)
        .order_by(FocusSession.created_at.desc())
        .offset((page - 1) * page_size)
        .limit(page_size)
    ).scalars()
    return {
        "items": [session_service.session_view(s) for s in rows],
        "page": page,
        "page_size": page_size,
    }


@router.get("/sessions/{session_id}")
def get_session(
    session_id: uuid.UUID,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    return session_service.session_view(session_service.get_session(db, user, session_id))


@router.post("/sessions/{session_id}/events:batch")
def upload_events(
    session_id: uuid.UUID,
    body: EventBatchIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    session = session_service.get_session(db, user, session_id)
    payload = [event.model_dump() for event in body.events]
    return event_service.ingest_events(db, session, payload)


@router.post("/sessions/{session_id}/protect")
def protect_session(
    session_id: uuid.UUID,
    body: ProtectIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    session = session_service.get_session(db, user, session_id)
    return session_service.session_view(event_service.mark_protected(db, session, body.reason))


@router.post("/sessions/{session_id}/settle")
def settle(
    session_id: uuid.UUID,
    body: SettleIn,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, Any]:
    session = session_service.get_session(db, user, session_id)
    return settle_session(
        db,
        session,
        idempotency_key=body.idempotency_key,
        exit_requested=body.exit_requested,
        protected_reason=body.protected_reason,
    )
