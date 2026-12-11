from __future__ import annotations

import uuid
from datetime import datetime
from typing import Any

from sqlalchemy import CheckConstraint, DateTime, Float, ForeignKey, Integer, String
from sqlalchemy.orm import Mapped, mapped_column

from app.db.session import Base, JSONType, utcnow

SESSION_STATUSES = (
    "DRAFT",
    "READY",
    "STARTING",
    "ACTIVE",
    "EXIT_CONFIRM",
    "SETTLING",
    "PROTECTED",
    "SETTLED",
    "START_FAILED",
    "SETTLEMENT_RETRY",
    "CANCELLED",
)


class FocusSession(Base):
    """专注任务。任务开始时快照规则，任务中不随远端配置变化。"""

    __tablename__ = "focus_sessions"
    __table_args__ = (
        CheckConstraint(
            "status IN ('DRAFT','READY','STARTING','ACTIVE','EXIT_CONFIRM','SETTLING',"
            "'PROTECTED','SETTLED','START_FAILED','SETTLEMENT_RETRY','CANCELLED')",
            name="ck_session_status",
        ),
        CheckConstraint("hold_amount >= 0", name="ck_session_hold_non_negative"),
    )

    session_id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.user_id"), index=True)
    status: Mapped[str] = mapped_column(String(24), default="ACTIVE")
    mode: Mapped[str] = mapped_column(String(16))
    duration_sec: Mapped[int] = mapped_column(Integer)
    hold_amount: Mapped[int] = mapped_column(Integer)
    title: Mapped[str | None] = mapped_column(String(64), nullable=True)
    start_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
    planned_end_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    end_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    rule_version: Mapped[str] = mapped_column(String(32))
    rule_snapshot: Mapped[dict[str, Any]] = mapped_column(JSONType)
    protection_reason: Mapped[str | None] = mapped_column(String(48), nullable=True)
    result: Mapped[dict[str, Any] | None] = mapped_column(JSONType, nullable=True)
    version: Mapped[int] = mapped_column(Integer, default=0)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)


class FocusEvent(Base):
    """候选/判定事件。事件只记录证据，扣减在结算时统一计算。"""

    __tablename__ = "focus_events"
    __table_args__ = (
        CheckConstraint(
            "verdict IN ('pending','deductible','exempt','protected')",
            name="ck_event_verdict",
        ),
    )

    event_id: Mapped[uuid.UUID] = mapped_column(primary_key=True)
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.user_id"), index=True)
    session_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("focus_sessions.session_id"), index=True
    )
    category: Mapped[str] = mapped_column(String(24))
    app_token: Mapped[str] = mapped_column(String(128))
    start_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    end_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    source: Mapped[str] = mapped_column(String(24), default="usage_stats")
    quality: Mapped[str] = mapped_column(String(16), default="normal")
    confidence: Mapped[float] = mapped_column(Float, default=1.0)
    dedup_key: Mapped[str] = mapped_column(String(160), unique=True)
    verdict: Mapped[str] = mapped_column(String(16), default="pending")
    reason_code: Mapped[str | None] = mapped_column(String(48), nullable=True)
    deducted_amount: Mapped[int] = mapped_column(Integer, default=0)
    rule_version: Mapped[str] = mapped_column(String(32))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
