from __future__ import annotations

import uuid
from datetime import datetime
from typing import Any

from sqlalchemy import CheckConstraint, DateTime, ForeignKey, Integer, String
from sqlalchemy.orm import Mapped, mapped_column

from app.db.session import Base, JSONType, utcnow


class SettlementIntent(Base):
    """结算意图：断网/事务失败时保留，按幂等键重试，重复请求返回同一结果。"""

    __tablename__ = "settlement_intents"
    __table_args__ = (
        CheckConstraint(
            "status IN ('PENDING','RETRYING','SETTLED','FAILED')", name="ck_intent_status"
        ),
    )

    intent_id: Mapped[uuid.UUID] = mapped_column(primary_key=True, default=uuid.uuid4)
    session_id: Mapped[uuid.UUID] = mapped_column(
        ForeignKey("focus_sessions.session_id"), index=True
    )
    user_id: Mapped[uuid.UUID] = mapped_column(ForeignKey("users.user_id"), index=True)
    payload: Mapped[dict[str, Any]] = mapped_column(JSONType)
    result: Mapped[dict[str, Any] | None] = mapped_column(JSONType, nullable=True)
    status: Mapped[str] = mapped_column(String(16), default="PENDING")
    idempotency_key: Mapped[str] = mapped_column(String(128), unique=True)
    retry_count: Mapped[int] = mapped_column(Integer, default=0)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=utcnow)
